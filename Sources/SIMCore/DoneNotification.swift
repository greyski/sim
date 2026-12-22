import Foundation
import Intents
import UserNotifications

/// Dresses a "buddy is done" notification as a message from the buddy, so its
/// picture shows in place of the app icon. Apps without the communication
/// notifications entitlement get the picture as an attachment instead.
public enum DoneNotification {
    public static func dress(_ content: UNMutableNotificationContent, as note: PushNote) async -> UNNotificationContent {
        guard let png = picture(note) else { return content }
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
