import Darwin
import Foundation

/// Agent processes SIM starts for its chats, whatever the agent.
@MainActor
enum SIMProcesses {
    /// Lets the live-session check tell SIM's chats from terminal sessions.
    static var own: Set<Int32> = []

    /// Call at quit, where `onDisappear` and `deinit` don't run.
    static func stopAll() {
        for pid in own { kill(pid, SIGTERM) }
        own.removeAll()
    }

    /// Set in the environment of every agent process SIM starts, so any agent's
    /// leftovers can be found whether or not it takes its prompt on the command line.
    nonisolated static let markerKey = "SIM_AGENT"
    private nonisolated static let marker = Data((markerKey + "=1").utf8)
    /// What processes from SIM versions before the marker carried: the system prompt.
    private nonisolated static let oldMarker = Data(Choices.systemPrompt.prefix(40).utf8)

    /// A SIM chat orphaned by a previous app run: reparented to launchd and
    /// started by SIM (its environment and arguments are both in KERN_PROCARGS2).
    nonisolated static func isLeftoverSIMChat(_ pid: Int32) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_ppid == 1 else { return false }
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var len = 0
        guard sysctl(&mib, 3, nil, &len, nil, 0) == 0, len > 0 else { return false }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 3, &buf, &len, nil, 0) == 0 else { return false }
        let args = Data(buf[..<len])
        return args.range(of: marker) != nil || args.range(of: oldMarker) != nil
    }
}
