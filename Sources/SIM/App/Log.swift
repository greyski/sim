import Foundation

/// A minimal debug log appended to ~/Library/Logs/SIM.log with ISO 8601
/// timestamps. Writes are serialized on a background queue, so calls are
/// safe from any thread, keep their order, and never block the caller.
enum Log {
    private static let url = Paths.log
    private static let queue = DispatchQueue(label: "sim.log", qos: .utility)

    static func info(_ msg: String) {
        let line = "\(Date.now.formatted(.iso8601)) \(msg)\n"
        queue.async {
            if let h = try? FileHandle(forWritingTo: url) {
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: Data(line.utf8))
                try? h.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}
