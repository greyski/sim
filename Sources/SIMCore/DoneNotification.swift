import Foundation
import Intents
import UserNotifications
#if os(macOS)
import Security
#endif

/// Dresses a "buddy is done" notification as a message from the buddy, so its
/// picture shows in place of the app icon. Apps without the communication
/// notifications entitlement get the picture as an attachment instead.
public enum DoneNotification {
    public static func dress(_ content: UNMutableNotificationContent, as note: PushNote) async -> UNNotificationContent {
        guard let png = picture(note) else { return content }
        // Without the entitlement the system drops the picture silently instead of failing.
        guard entitled else {
            if let a = attachment(png) { content.attachments = [a] }
            return content
        }
        let face = INImage(imageData: png)
        let sender = INPerson(personHandle: INPersonHandle(value: note.chat, type: .unknown), nameComponents: nil,
                              displayName: note.name, image: face, contactIdentifier: nil, customIdentifier: note.chat)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText, content: note.body,
                                         speakableGroupName: nil, conversationIdentifier: note.chat,
                                         serviceName: nil, sender: sender, attachments: nil)
        #if !os(macOS)
        intent.setImage(face, forParameterNamed: \.sender)
        #endif
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        do {
            try await interaction.donate()
            return try content.updating(from: intent)
        } catch {
            if let a = attachment(png) { content.attachments = [a] }
            return content
        }
    }

    /// Whether this build may show a sender picture in place of the app icon.
    static let entitled: Bool = {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let key = "com.apple.developer.usernotifications.communication" as CFString
        return SecTaskCopyValueForEntitlement(task, key, nil) as? Bool == true
        #else
        return true
        #endif
    }()

    /// The buddy's icon on its color; nil without an icon.
    public static func picture(_ note: PushNote) -> Data? {
        guard let id = note.icon, let file = IconCatalog.file(id), let icon = BuddyAvatar.icon(at: file) else { return nil }
        return BuddyAvatar.png(icon: icon, tint: note.tint.flatMap(Tint.named) ?? .sky)
    }

    private static func attachment(_ png: Data) -> UNNotificationAttachment? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("buddy-\(UUID().uuidString).png")
        guard (try? png.write(to: url)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "buddy", url: url)
    }
}
