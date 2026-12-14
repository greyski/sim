import CryptoKit
import Foundation
import Network
import Security

/// What a phone needs to reach one Mac: its Bonjour name, a shared key, and
/// optionally a relay for when they aren't on the same network.
/// The Mac shows it as a QR code; scanning it opens the phone app with the link.
public struct Pairing: Codable, Sendable, Equatable {
    public static let serviceType = "_sim._tcp"
    public static let scheme = "sim-pair"
    /// The shared relay. Anyone can host their own; see relay/README.md.
    public static let defaultRelay = URL(string: "wss://relay.kingween.com")!

    /// The Mac's Bonjour service name.
    public var service: String
    /// 32 random bytes, used as the TLS pre-shared key.
    public var key: Data
    /// A relay other than the default, if the Mac's owner picked one.
    public var relay: URL?

    public init(service: String, key: Data, relay: URL? = nil) {
        self.service = service
        self.key = key
        self.relay = relay
    }

    /// The relay to use: the chosen one, or the default.
    public var relayURL: URL { relay ?? Pairing.defaultRelay }

    /// Keys and room for the relay, all derived from the pairing key.
    public var relayKeys: RelayKeys { RelayKeys(secret: key) }

    /// A relay address typed or scanned: a `ws://` or `wss://` URL with a host.
    public static func relayURL(_ text: String) -> URL? {
        guard let u = URL(string: text.trimmingCharacters(in: .whitespaces)),
              let scheme = u.scheme?.lowercased(), scheme == "wss" || scheme == "ws",
              let host = u.host, !host.isEmpty else { return nil }
        return u
    }

    public static func fresh(service: String) -> Pairing {
        Pairing(service: service, key: SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    }

    /// `sim-pair://pair?n=<service>&k=<key, base64url>[&r=<relay>]`
    public var url: URL {
        var c = URLComponents()
        c.scheme = Pairing.scheme
        c.host = "pair"
        c.queryItems = [URLQueryItem(name: "n", value: service), URLQueryItem(name: "k", value: Pairing.base64url(key))]
        if let relay { c.queryItems?.append(URLQueryItem(name: "r", value: relay.absoluteString)) }
        return c.url!
    }

    public init?(url: URL) {
        guard url.scheme == Pairing.scheme,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let n = items.first(where: { $0.name == "n" })?.value, !n.isEmpty,
              let k = items.first(where: { $0.name == "k" })?.value.flatMap(Pairing.unbase64url), k.count == 32
        else { return nil }
        // A missing or unusable relay falls back to the default.
        self.init(service: n, key: k, relay: items.first(where: { $0.name == "r" })?.value.flatMap(Pairing.relayURL))
    }

    /// TLS over TCP, authenticated by the shared key alone. Only a device holding
    /// the key can connect, and everything sent is encrypted.
    public func parameters() -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let sec = tls.securityProtocolOptions
        let identity = Data("sim".utf8)
        key.withUnsafeBytes { k in
            identity.withUnsafeBytes { i in
                sec_protocol_options_add_pre_shared_key(sec, DispatchData(bytes: k) as __DispatchData,
                                                        DispatchData(bytes: i) as __DispatchData)
            }
        }
        sec_protocol_options_append_tls_ciphersuite(sec, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        let p = NWParameters(tls: tls, tcp: tcp)
        p.includePeerToPeer = false
        return p
    }

    static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func unbase64url(_ s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }
}

/// One connection carrying length-prefixed JSON messages. Callbacks arrive on
/// the main queue.
public final class WireChannel: @unchecked Sendable {
    public let connection: NWConnection
    public var onMessage: (@MainActor (Data) -> Void)?
    public var onState: (@MainActor (ChannelState) -> Void)?
    private var buffer = Data()
    private var unviable: DispatchWorkItem?
    private static let maxFrame = 32 << 20
    /// How long a ready connection may have no usable path before it's given up.
    static let viabilityGrace: TimeInterval = 4

    public init(_ connection: NWConnection) {
        self.connection = connection
    }

    public func start() {
        connection.stateUpdateHandler = { [weak self] s in
            MainActor.assumeIsolated { self?.onState?(WireChannel.state(s)) }
        }
        // A dead network path otherwise goes unnoticed until keepalives time out.
        connection.viabilityUpdateHandler = { [weak self] viable in
            guard let self else { return }
            self.unviable?.cancel()
            self.unviable = nil
            guard !viable else { return }
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.connection.state == .ready else { return }
                self.cancel()
            }
            self.unviable = item
            DispatchQueue.main.asyncAfter(deadline: .now() + WireChannel.viabilityGrace, execute: item)
        }
        receive()
        connection.start(queue: .main)
    }

    public func cancel() {
        unviable?.cancel()
        connection.cancel()
    }

    public var isReady: Bool { connection.state == .ready }

    public func send(frame body: Data) {
        var len = UInt32(body.count).bigEndian
        connection.send(content: Data(bytes: &len, count: 4) + body, completion: .contentProcessed { _ in })
    }

    private static func state(_ s: NWConnection.State) -> ChannelState {
        switch s {
        case .setup, .preparing: .connecting
        case .ready: .ready
        case .waiting(.tls): .refused
        case .waiting(let e): .waiting(e.localizedDescription)
        case .failed(let e): .failed(e.localizedDescription)
        case .cancelled: .cancelled
        @unknown default: .connecting
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            while self.buffer.count >= 4 {
                let len = self.buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
                guard len <= WireChannel.maxFrame else { self.cancel(); return }
                guard self.buffer.count >= 4 + len else { break }
                let body = self.buffer.subdata(in: self.buffer.startIndex + 4 ..< self.buffer.startIndex + 4 + len)
                self.buffer.removeSubrange(self.buffer.startIndex ..< self.buffer.startIndex + 4 + len)
                MainActor.assumeIsolated { self.onMessage?(body) }
            }
            if done || error != nil { self.cancel() } else { self.receive() }
        }
    }
}

// Declared apart from the class so it stays nonisolated; its callbacks hop to main.
extension WireChannel: FrameChannel {}
