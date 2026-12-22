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

    /// AES-GCM over the payload, authenticating `context` alongside it.
    public func seal(_ payload: Data, from role: RelayChannel.Role, context: Data = Data()) throws -> Data {
        try AES.GCM.seal(payload, using: sealingKey(from: role), authenticating: context).combined!
    }

    /// Opens a frame sent by the other role. Throws if it was tampered with,
    /// sealed for the other direction, or sealed with a different `context`.
    public func open(_ frame: Data, as role: RelayChannel.Role, context: Data = Data()) throws -> Data {
        let sender: RelayChannel.Role = role == .mac ? .phone : .mac
        return try AES.GCM.open(AES.GCM.SealedBox(combined: frame), using: sealingKey(from: sender), authenticating: context)
    }
}

/// Replay protection for one relay link, in constant memory and without clocks.
///
/// Each side picks a fresh random nonce whenever the other side (re)appears and
/// announces it in a sealed hello. Every message then authenticates the
/// receiver's current nonce and a counter that only goes up, so a frame can't
/// be accepted twice or carried over from an earlier session.
public struct RelaySession: Sendable {
    public enum Inbound: Equatable, Sendable {
        /// The other side announced its nonce. `changed` means it's new, so
        /// earlier messages may have been lost; `answer` goes back to it.
        case peer(changed: Bool, answer: Data?)
        case message(Data)
    }

    private enum Kind: UInt8 { case hello = 0, message = 1 }

    let keys: RelayKeys
    let role: RelayChannel.Role
    private(set) var local = RelaySession.nonce()
    /// The other side's nonce; messages can go out once it's known.
    public private(set) var peer: Data?
    private var sent: UInt64 = 0
    private var received: UInt64 = 0

    public init(keys: RelayKeys, role: RelayChannel.Role) {
        self.keys = keys
        self.role = role
    }

    public var isReady: Bool { peer != nil }

    /// Starts over with a fresh nonce and returns the hello announcing it.
    public mutating func restart() throws -> Data {
        rekey()
        peer = nil
        return try hello(reply: false)
    }

    /// The other side went away.
    public mutating func leave() { peer = nil }

    public mutating func seal(_ payload: Data) throws -> Data {
        guard let peer else { throw CryptoKitError.authenticationFailure }
        sent += 1
        let count = Self.bytes(sent)
        return Data([Kind.message.rawValue]) + count
            + (try keys.seal(payload, from: role, context: Data([Kind.message.rawValue]) + peer + count))
    }

    public mutating func open(_ frame: Data) throws -> Inbound {
        guard let first = frame.first, let kind = Kind(rawValue: first) else { throw CryptoKitError.authenticationFailure }
        let body = Data(frame.dropFirst())
        switch kind {
        case .hello:
            let plain = try keys.open(body, as: role, context: Data([first]))
            guard plain.count == 17 else { throw CryptoKitError.authenticationFailure }
            let reply = plain[plain.startIndex] == 1
            let nonce = Data(plain.dropFirst())
            // A fresh hello may come from a restarted sender whose counter began
            // again, so start over unless nothing was accepted under this nonce yet.
            if !reply && received > 0 { rekey() }
            let changed = nonce != peer
            peer = nonce
            return .peer(changed: changed, answer: reply ? nil : try hello(reply: true))
        case .message:
            guard body.count > 8 else { throw CryptoKitError.authenticationFailure }
            let count = body.prefix(8)
            let n = count.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            guard n > received else { throw CryptoKitError.authenticationFailure }
            let plain = try keys.open(Data(body.dropFirst(8)), as: role,
                                      context: Data([first]) + local + count)
            received = n
            return .message(plain)
        }
    }

    private func hello(reply: Bool) throws -> Data {
        Data([Kind.hello.rawValue])
            + (try keys.seal(Data([reply ? 1 : 0]) + local, from: role, context: Data([Kind.hello.rawValue])))
    }

    private mutating func rekey() {
        local = Self.nonce()
        received = 0
    }

    private static func nonce() -> Data { SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) } }

    static func bytes(_ n: UInt64) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } }
}

/// Splits messages into pieces small enough for the relay and puts them back
/// together, holding only a few partial messages at once.
///
/// Each piece is a flag byte (1 if more follow), an 8-byte message id, and data.
struct Reassembler {
    let maxPartial: Int
    let maxBuffered: Int
    let maxMessage: Int
    private var partial: [UInt64: Data] = [:]
    /// Ids in `partial`, oldest first.
    private var order: [UInt64] = []
    private(set) var buffered = 0

    init(maxPartial: Int = 4, maxBuffered: Int = 64 << 20, maxMessage: Int = 32 << 20) {
        self.maxPartial = maxPartial
        self.maxBuffered = maxBuffered
        self.maxMessage = maxMessage
    }

    var pending: Int { partial.count }

    static func pieces(of message: Data, chunk: Int) -> [Data] {
        let id = RelaySession.bytes(UInt64.random(in: .min ... .max))
        var out: [Data] = []
        var at = message.startIndex
        repeat {
            let end = min(at + chunk, message.endIndex)
            out.append(Data([end < message.endIndex ? 1 : 0]) + id + message[at..<end])
            at = end
        } while at < message.endIndex
        return out
    }

    /// Adds one piece; returns the whole message once its last piece is in.
    /// Messages over `maxMessage` are dropped, and the oldest partial ones make
    /// room when too many are open or too much is buffered.
    mutating func add(_ piece: Data) -> Data? {
        guard piece.count > 9 else { return nil }
        let more = piece[piece.startIndex] & 1 == 1
        let id = piece[piece.startIndex + 1 ..< piece.startIndex + 9].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        var whole = take(id) ?? Data()
        whole.append(piece[(piece.startIndex + 9)...])
        guard whole.count <= maxMessage else { return nil }
        guard more else { return whole }
        while let oldest = order.first, order.count >= maxPartial || buffered + whole.count > maxBuffered {
            _ = take(oldest)
        }
        partial[id] = whole
        order.append(id)
        buffered += whole.count
        return nil
    }

    mutating func clear() {
        partial = [:]
        order = []
        buffered = 0
    }

    private mutating func take(_ id: UInt64) -> Data? {
        guard let d = partial.removeValue(forKey: id) else { return nil }
        order.removeAll { $0 == id }
        buffered -= d.count
        return d
    }
}

/// A channel through a WebSocket relay (`<relay>/r/<room>?role=mac|phone`).
/// The relay pairs one mac with its phones and forwards binary messages between
/// them; every message is sealed with `RelayKeys`, so it only ever sees ciphertext.
///
/// Ready means the other side is in the room and the two have swapped
/// `RelaySession` nonces; it's reported again whenever the other side's nonce
/// changes, so callers can resync. Drops reconnect with backoff
/// until `cancel()`. Callbacks arrive on the main queue.
@MainActor
public final class RelayChannel: FrameChannel {
    public enum Role: String, Sendable { case mac, phone }

    public var onMessage: (@MainActor (Data) -> Void)?
    public var onState: (@MainActor (ChannelState) -> Void)?
    /// The relay's own text notes other than peer up and down, like `{"push":"on"}`.
    public var onNote: (@MainActor ([String: String]) -> Void)?
    public private(set) var isReady = false

    public let url: URL
    public let role: Role
    private let keys: RelayKeys
    private let session: URLSession
    private var link: RelaySession

    private var task: URLSessionWebSocketTask?
    /// Bumped on every reconnect so callbacks from an old socket are ignored.
    private var generation = 0
    private var stopped = true
    private var backoff: TimeInterval = 1
    private var retry: Task<Void, Never>?
    private var nextPing: Task<Void, Never>?
    private var pongDue: Task<Void, Never>?
    private var pieces = Reassembler()

    /// Relays cap message size, so big frames go out in pieces.
    static let chunk = 256 << 10

    public init(url: URL, role: Role, keys: RelayKeys, session: URLSession = .shared) {
        self.url = url
        self.role = role
        self.keys = keys
        self.session = session
        link = RelaySession(keys: keys, role: role)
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
        guard isReady, let sealed = try? link.seal(frame) else { return }
        transmit(sealed)
    }

    /// A text note for the relay itself, sent whether or not the other side is there.
    /// Only for relays that said they take it; older ones close on text.
    public func sendNote(_ note: [String: String]) {
        guard let task, let d = try? JSONEncoder().encode(note) else { return }
        task.send(.string(String(decoding: d, as: UTF8.self))) { _ in }
    }

    private func transmit(_ sealed: Data) {
        guard let task else { return }
        for piece in Reassembler.pieces(of: sealed, chunk: Self.chunk) { task.send(.data(piece)) { _ in } }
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
        pieces.clear()
        link.leave()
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
                // Sent to both sides whenever one (re)joins: start a fresh session.
                isReady = false
                if let hello = try? link.restart() { transmit(hello) }
            case "down":
                isReady = false
                link.leave()
                onState?(.waiting("The other side left."))
            default: onNote?(note)
            }
        case .data(let d):
            if let whole = pieces.add(d) { deliver(whole) }
        case .failed, .replaced: break
        }
    }

    private func deliver(_ sealed: Data) {
        switch try? link.open(sealed) {
        case .message(let payload): onMessage?(payload)
        case .peer(let changed, let answer):
            if let answer { transmit(answer) }
            if changed {
                isReady = true
                onState?(.ready)
            }
        case nil: break
        }
    }
}
