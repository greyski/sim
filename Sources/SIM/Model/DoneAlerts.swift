import AppKit
import Foundation
import SIMCore
import UserNotifications

/// Tells the person when a buddy finishes working: a notification for each
/// chat whose work ends while its window isn't in front. Clicking one opens
/// the chat.
@MainActor
final class DoneAlerts: NSObject {
    static let shared = DoneAlerts()

    /// How long a buddy must stay idle before it counts as done, so a turn
    /// that wakes back up for a finished background task doesn't alert twice.
    var settle: Duration = .seconds(3)
    /// Where alerts go; replaced in tests.
    var post: @MainActor (PushNote) -> Void = {
        if DoneAlerts.onMac { DoneAlerts.notify($0) }
        if DoneAlerts.onPhone { PhoneBridge.shared.pushDone($0) }
    }

    /// Settings: alert here, and push to a paired phone. Both on unless turned off.
    static let macKey = "doneAlertsOnMac"
    static let phoneKey = "doneAlertsOnPhone"
    static var onMac: Bool { Paths.defaults.object(forKey: macKey) as? Bool ?? true }
    static var onPhone: Bool { Paths.defaults.object(forKey: phoneKey) as? Bool ?? true }
    /// Whether the chat is already in front, where an alert adds nothing.
    var inFront: @MainActor (_ sessionId: String) -> Bool = { AppState.shared.isInFront($0) }

    private var pending: [String: Task<Void, Never>] = [:]
    private var asked = false

    /// Called on each change to whether a chat is working.
    /// `note` is read once the work has settled, so it sees how the turn ended.
    func working(_ sessionId: String, _ on: Bool, note: @escaping () -> PushNote) {
        pending.removeValue(forKey: sessionId)?.cancel()
        guard !on else { return }
        pending[sessionId] = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.settle)
            guard !Task.isCancelled else { return }
            self.pending[sessionId] = nil
            if !self.inFront(sessionId) { self.post(note()) }
        }
    }

    /// A message that isn't the end of a turn, like a scheduled run's report.
    func tell(_ note: PushNote) {
        if !inFront(note.chat) { post(note) }
    }

    /// Asks once for permission, then posts. Needs a real app bundle.
    private static func notify(_ note: PushNote) {
        guard Bundle.main.bundleIdentifier != nil, Paths.sandbox == nil else { return }
        let center = UNUserNotificationCenter.current()
        shared.prepare(center)
        let sessionId = note.chat
        Task {
            let content = UNMutableNotificationContent()
            content.title = note.name
            content.body = note.body
            content.sound = .default
            content.userInfo = ["sessionId": sessionId]
            let dressed = await DoneNotification.dress(content, as: note)
            // One alert per chat: a newer one replaces the last.
            let request = UNNotificationRequest(identifier: "done." + sessionId, content: dressed, trigger: nil)
            do { try await center.add(request) } catch { Log.info("alerts: couldn't post: \(error.localizedDescription)") }
        }
    }

    /// What a done alert says, with the buddy's icon and color for its picture.
    static func note(_ sessionId: String, _ name: String, question: String? = nil, message: String? = nil) -> PushNote {
        PushNote(chat: sessionId, name: name, icon: BuddyIcons.icon(for: sessionId), tint: Tints.saved(sessionId)?.name,
                 question: question, message: message)
    }

    private func prepare(_ center: UNUserNotificationCenter) {
        guard !asked else { return }
        asked = true
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Log.info("alerts: permission \(granted ? "granted" : "not granted")")
        }
    }

    /// Sets the click handler early, so a click that launched SIM still opens its chat.
    func start() {
        guard Bundle.main.bundleIdentifier != nil, Paths.sandbox == nil else { return }
        UNUserNotificationCenter.current().delegate = self
    }
}

extension DoneAlerts: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["sessionId"] as? String else { return }
        await MainActor.run {
            NSApp.activate()
            IMWindows.show(IMRef(key: id))
        }
    }

    /// SIM in front still shows alerts for chats that aren't.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
