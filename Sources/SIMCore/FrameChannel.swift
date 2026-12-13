import Foundation

/// Where a channel is in its life. Kept transport-neutral so callers can treat
/// a direct connection and a relayed one the same way.
public enum ChannelState: Equatable, Sendable {
    case connecting
    /// The other end is there; frames sent now get delivered.
    case ready
    /// Not through yet, or the other end went away. The channel may recover on its own.
    case waiting(String)
    /// The other end turned down our key.
    case refused
    case failed(String)
    case cancelled
}

/// A two-way pipe for whole messages. Implementations deliver callbacks on the
/// main queue and are used from the main actor.
@MainActor
public protocol FrameChannel: AnyObject {
    var onMessage: (@MainActor (Data) -> Void)? { get set }
    var onState: (@MainActor (ChannelState) -> Void)? { get set }
    var isReady: Bool { get }
    func start()
    func cancel()
    /// Sends one message. Dropped if the channel isn't up.
    func send(frame: Data)
}

public extension FrameChannel {
    /// Sends a value as one JSON message.
    func send<T: Encodable>(_ value: T) {
        guard let body = try? JSONEncoder().encode(value) else { return }
        send(frame: body)
    }
}
