import SIMCore
import UserNotifications

/// Opens the sealed note in a "buddy is done" push, so the banner names the
/// buddy and a tap opens its chat. Left as the generic text if it can't.
final class NotificationService: UNNotificationServiceExtension {
    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            return contentHandler(request.content)
        }
        guard let sealed = content.userInfo["s"] as? String, let note = PairingStore.load()?.relayKeys.openPush(sealed) else {
            return contentHandler(content)
        }
        content.title = note.name
        content.body = note.body
        content.threadIdentifier = note.chat
        content.userInfo["chat"] = note.chat
        // The system calls in once per push and waits for the handler; nothing else touches these.
        nonisolated(unsafe) let handler = contentHandler, pending = content
        Task { handler(await DoneNotification.dress(pending, as: note)) }
    }
}
