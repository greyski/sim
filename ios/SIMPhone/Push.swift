import SIMCore
import UIKit
import UserNotifications

/// Push notifications for "buddy is done": asks permission once a Mac that can
/// send them is connected, hands the token to the Mac, and opens a tapped chat.
@MainActor
final class Push: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let shared = Push()

    /// This device's token, hex, once registered.
    private(set) var token: String?

    #if DEBUG
    static let sandbox = true
    #else
    static let sandbox = false
    #endif

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = Push.shared
        return true
    }

    /// Asks for permission the first time, then registers for a token.
    func enable() {
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    /// Stops pushes from the Mac, for unpairing.
    func disable() {
        token = nil
        UIApplication.shared.unregisterForRemoteNotifications()
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Push.shared.token = hex
        PhoneLink.shared.sendPushToken()
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Events.record("push.failed", ["reason": error.localizedDescription])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let chat = response.notification.request.content.userInfo["chat"] as? String
        await MainActor.run { if let chat { PhoneLink.shared.tappedChat = chat } }
    }

    /// In the app, alerts still show, except for the chat already on screen.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let chat = notification.request.content.userInfo["chat"] as? String
        let showing = await MainActor.run { chat.map { PhoneLink.shared.isOpen($0) } ?? false }
        return showing ? [] : [.banner, .sound]
    }
}
