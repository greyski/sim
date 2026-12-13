import CryptoKit
import Foundation

/// Keys for talking through a relay that can't read what it carries. Everything
/// comes from one shared secret through HKDF: a room id the relay sees, and one
/// sealing key per direction so a frame can't be bounced back to its sender.
public struct RelayKeys: Sendable {
    /// Hex SHA-256 of a derived room secret. Safe to show the relay: it can't be
    /// turned back into the secret or the keys.
    public let room: String
    let hostToRemote: SymmetricKey
    let remoteToHost: SymmetricKey

    /// How far a frame's timestamp may be from now before it's treated as a replay.
    static let window: TimeInterval = 300

    public init(secret: Data, context: String = "sim-relay-v1") {
        let ikm = SymmetricKey(data: secret)
        func derive(_ label: String) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: Data(context.utf8), info: Data(label.utf8),
                                   outputByteCount: 32)
        }
        let roomSecret = derive("room").withUnsafeBytes { Data($0) }
        room = SHA256.hash(data: roomSecret).map { String(format: "%02x", $0) }.joined()
        hostToRemote = derive("host to remote")
        remoteToHost = derive("remote to host")
    }

    func sealingKey(from role: RelayChannel.Role) -> SymmetricKey {
        role == .mac ? hostToRemote : remoteToHost
    }

    /// AES-GCM over an 8-byte millisecond timestamp plus the payload.
    public func seal(_ payload: Data, from role: RelayChannel.Role, at date: Date = .now) throws -> Data {
        var ms = UInt64(max(0, date.timeIntervalSince1970 * 1000)).bigEndian
        let box = try AES.GCM.seal(Data(bytes: &ms, count: 8) + payload, using: sealingKey(from: role))
        return box.combined!
    }

    /// Opens a frame sent by the other role. Throws if it was tampered with, sealed
    /// for the other direction, or stamped too far from `now`.
    public func open(_ frame: Data, as role: RelayChannel.Role, now: Date = .now) throws -> Data {
        let sender: RelayChannel.Role = role == .mac ? .phone : .mac
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: frame), using: sealingKey(from: sender))
        guard plain.count >= 8 else { throw CryptoKitError.authenticationFailure }
        let ms = plain.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let sent = Date(timeIntervalSince1970: Double(ms) / 1000)
        guard abs(sent.timeIntervalSince(now)) <= Self.window else { throw CryptoKitError.authenticationFailure }
        return Data(plain.dropFirst(8))
    }
}

/// A channel through a WebSocket relay (`<relay>/r/<room>?role=mac|phone`).
/// The relay pairs one mac with its phones and forwards binary messages between
/// them; every message is sealed with `RelayKeys`, so it only ever sees ciphertext.
///
/// Ready means the other side is in the room too. Drops reconnect with backoff
/// until `cancel()`. Callbacks arrive on the main queue.
@MainActor
public final class RelayChannel: FrameChannel {
    public enum Role: String, Sendable { case mac, phone }

    public var onMessage: (@MainActor (Data) -> Void)?
    public var onState: (@MainActor (ChannelState) -> Void)?
    public private(set) var isReady = false

    public let url: URL
    public let role: Role
    private let keys: RelayKeys
    private let session: URLSession

    private var task: URLSessionWebSocketTask?
    /// Bumped on every reconnect so callbacks from an old socket are ignored.
    private var generation = 0
    private var stopped = true
    private var backoff: TimeInterval = 1
    private var retry: Task<Void, Never>?
    private var nextPing: Task<Void, Never>?
    private var pongDue: Task<Void, Never>?
    /// Fragments of large messages, by message id.
    private var partial: [UInt64: Data] = [:]
    /// Nonces opened recently, so a replayed frame is dropped.
    private var seen: [Data: Date] = [:]

    /// Relays cap message size, so big frames go out in pieces.
    static let chunk = 256 << 10
    static let maxMessage = 32 << 20

    public init(url: URL, role: Role, keys: RelayKeys, session: URLSession = .shared) {
        self.url = url
        self.role = role
        self.keys = keys
        self.session = session
    }

    public func start() {
        guard stopped else { return }
        stopped = false
        connect()
    }

    public func cancel() {
        guard !stopped else { return }
        stopped = true
        teardown()
        retry?.cancel()
        onState?(.cancelled)
    }

    public func send(frame: Data) {
        guard isReady, let task, let sealed = try? keys.seal(frame, from: role) else { return }
        var id = UInt64.random(in: .min ... .max).bigEndian
        let idBytes = Data(bytes: &id, count: 8)
        var at = sealed.startIndex
        repeat {
            let end = min(at + Self.chunk, sealed.endIndex)
            let more: UInt8 = end < sealed.endIndex ? 1 : 0
            task.send(.data(Data([more]) + idBytes + sealed[at..<end])) { _ in }
            at = end
        } while at < sealed.endIndex
    }

    // MARK: Connection

    private func connect() {
        teardown()
        let gen = generation
        var c = URLComponents(url: url.appendingPathComponent("r").appendingPathComponent(keys.room),
                              resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "role", value: role.rawValue)]
        let t = session.webSocketTask(with: c.url!)
        t.maximumMessageSize = 2 << 20
        task = t
        t.resume()
        onState?(.connecting)
        receive(t, gen)
        ping(t, gen)
    }

    private func teardown() {
        generation += 1
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        nextPing?.cancel()
        pongDue?.cancel()
        partial = [:]
        isReady = false
    }

    private func drop(_ why: String) {
        teardown()
        onState?(.waiting(why))
        let delay = backoff * Double.random(in: 0.8...1.2)
        backoff = min(backoff * 2, 30)
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, !self.stopped else { return }
            self.connect()
        }
    }

    private enum Incoming: Sendable { case data(Data), text(String), failed(String), replaced }

    /// Close code the relay uses when a newer connection took this one's place.
    nonisolated static let replacedCode = 4000

    private func receive(_ t: URLSessionWebSocketTask, _ gen: Int) {
        t.receive { [weak self] result in
            let msg: Incoming = switch result {
            case .success(.data(let d)): .data(d)
            case .success(.string(let s)): .text(s)
            case .success: .text("")
            case .failure where t.closeCode.rawValue == RelayChannel.replacedCode: .replaced
            case .failure(let e): .failed(e.localizedDescription)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, gen == self.generation else { return }
                    switch msg {
                    case .failed(let why): return self.drop(why)
                    case .replaced:
                        // Reconnecting would just push the newer one out in turn.
                        self.stopped = true
                        self.teardown()
                        self.onState?(.failed("Another connection with the same key took over."))
                        return
                    default: break
                    }
                    self.handle(msg)
                    if gen == self.generation { self.receive(t, gen) }
                }
            }
        }
    }

    /// Pings keep idle sockets alive through NAT and notice dead ones; a pong
    /// also proves the socket opened, so the backoff starts over.
    private func ping(_ t: URLSessionWebSocketTask, _ gen: Int) {
        t.sendPing { [weak self] error in
            let failed = error?.localizedDescription
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, gen == self.generation else { return }
                    if let failed { self.drop(failed); return }
                    self.backoff = 1
                    self.pongDue?.cancel()
                    self.nextPing = Task { [weak self] in
                        try? await Task.sleep(for: .seconds(20))
                        guard let self, !Task.isCancelled, gen == self.generation else { return }
                        self.ping(t, gen)
                    }
                }
            }
        }
        pongDue?.cancel()
        pongDue = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, !Task.isCancelled, gen == self.generation else { return }
            self.drop("The relay stopped answering.")
        }
    }

    private func handle(_ msg: Incoming) {
        switch msg {
        case .text(let s):
            // The relay's own notes: {"peer":"up"} or {"peer":"down"}.
            guard let note = try? JSONDecoder().decode([String: String].self, from: Data(s.utf8)) else { return }
            switch note["peer"] {
            case "up":
                // Sent again when a peer reconnects, so it can resync.
                isReady = true
                onState?(.ready)
            case "down":
                isReady = false
                onState?(.waiting("The other side left."))
            default: break
            }
        case .data(let d):
            guard d.count > 9 else { return }
            let more = d[d.startIndex] & 1 == 1
            let id = d[d.startIndex + 1 ..< d.startIndex + 9].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            var whole = partial.removeValue(forKey: id) ?? Data()
            whole.append(d[(d.startIndex + 9)...])
            guard whole.count <= Self.maxMessage else { return }
            if more { partial[id] = whole; return }
            deliver(whole)
        case .failed, .replaced: break
        }
    }

    private func deliver(_ sealed: Data) {
        guard let payload = try? keys.open(sealed, as: role) else { return }
        let now = Date.now
        let nonce = Data(sealed.prefix(12))
        guard seen[nonce] == nil else { return }
        if seen.count >= 1024 { seen = seen.filter { now.timeIntervalSince($0.value) < RelayKeys.window * 2 } }
        seen[nonce] = now
        onMessage?(payload)
    }
}
