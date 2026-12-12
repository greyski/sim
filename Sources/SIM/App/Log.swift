import Foundation

/// Debug log at `Paths.log`. Safe from any thread; writes are queued in order.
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
