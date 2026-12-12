import Foundation

/// Progress verbs shown while the agent works.
///
/// The real list exists only inside the CLI binary, so it's scraped from
/// there; `fallback` is used until then or if that fails.
@MainActor
enum SpinnerVerbs {
    private static let fallback = ["Befuddling", "Booping", "Clauding", "Cogitating", "Noodling",
                                   "Percolating", "Pondering", "Schlepping", "Vibing", "Whatchamacalliting"]
    private static var words = fallback

    static func random() -> String { words.randomElement() ?? "Thinking" }

    static func loadInBackground() {
        Task.detached(priority: .utility) {
            if let list = fromBinary(), list.count >= 20 {
                await MainActor.run { words = list }
                Log.info("spinner verbs: \(list.count) from claude")
            }
        }
    }

    nonisolated private static func fromBinary() -> [String]? {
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
