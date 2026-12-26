import Foundation
import SIMCore

/// Progress verbs shown while an agent works: the agent's own when it has
/// them, else SIM's.
@MainActor
enum SpinnerVerbs {
    private static let fallback = ["Befuddling", "Booping", "Cogitating", "Noodling",
                                   "Percolating", "Pondering", "Schlepping", "Vibing", "Whatchamacalliting"]
    private static var words: [BackendID: [String]] = [:]

    static func random(for agent: BackendID) -> String { (words[agent] ?? fallback).randomElement() ?? "Thinking" }

    static func loadInBackground() {
        for agent in Backends.all {
            Task.detached(priority: .utility) {
                guard let list = agent.spinnerVerbs() else { return }
                await MainActor.run { words[agent.id] = list }
                Log.info("spinner verbs: \(list.count) from \(agent.name)")
            }
        }
    }
}
