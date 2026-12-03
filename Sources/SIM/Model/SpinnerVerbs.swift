import Foundation

/// Whimsical progress verbs ("Befuddling", "Booping", "Clauding"…) shown
/// while the agent works.
///
/// The canonical list is embedded in the installed `claude` binary rather
/// than exposed by any API, so `loadInBackground` scans the binary once off
/// the main thread and replaces the built-in fallback if it finds a
/// plausible list. `words` is written once, on the main actor.
enum SpinnerVerbs {
    private static let fallback = ["Befuddling", "Booping", "Clauding", "Cogitating", "Noodling",
                                   "Percolating", "Pondering", "Schlepping", "Vibing", "Whatchamacalliting"]
    nonisolated(unsafe) private static var words = fallback

    static func random() -> String { words.randomElement() ?? "Thinking" }

    /// Loads the list from the installed `claude`, off the main thread.
    static func loadInBackground() {
        Task.detached(priority: .utility) {
            if let list = fromBinary(), list.count >= 20 {
                await MainActor.run { words = list }
                Log.info("spinner verbs: \(list.count) from claude")
            }
        }
    }

    /// Extracts the verb array literal from the first `claude` found on disk.
    private static func fromBinary() -> [String]? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [home + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        guard let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path).resolvingSymlinksInPath(),
                                   options: .alwaysMapped),
              let start = data.range(of: Data("[\"Accomplishing\",".utf8)),
              let end = data.range(of: Data("]".utf8), in: start.upperBound..<min(data.count, start.upperBound + 20_000))
        else { return nil }
        let chunk = String(decoding: data[(start.lowerBound + 1)..<end.lowerBound], as: UTF8.self)
        let list = chunk.split(separator: ",").compactMap { part -> String? in
            let w = part.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            // Escaped (non-ASCII) words would display garbled.
            guard !w.isEmpty, !w.contains("\\"), w.count < 30 else { return nil }
            return w
        }
        return list.isEmpty ? nil : list
    }
}
