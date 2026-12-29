import AppKit
import CapsCore

/// Follows Claude in the background. It reads the end of recent session files in
/// ~/.claude/projects, keeps only "working" or "not working", and changes nothing there.
final class ClaudeWatcher: @unchecked Sendable {
    /// A session silent for this long was probably closed in the middle of a task.
    private static let staleAfter: TimeInterval = 600

    private let queue = DispatchQueue(label: "Claude watcher", qos: .utility)
    private let lock = NSLock()
    private var state = (open: false, coding: false)
    private var busy = false
    private var lastCheck = -Double.infinity

    // Used only on `queue`.
    private var seen: [URL: (modified: Date, working: Bool)] = [:]

    /// The latest known state. Starts a new check if the last one is over a second old.
    func read() -> (open: Bool, coding: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        return lock.withLock {
            if !busy, now - lastCheck > 0.9 {
                busy = true
                lastCheck = now
                queue.async { [self] in
                    let coding = isCoding()
                    let open = coding || Self.isOpen()
                    lock.withLock { state = (open, coding); busy = false }
                }
            }
            return state
        }
    }

    /// Checks right now, for the debug snapshot.
    func readNow() -> (open: Bool, coding: Bool) {
        queue.sync { (Self.isOpen(), isCoding()) }
    }

    private func isCoding() -> Bool {
        let files = FileManager.default
        let root = files.homeDirectoryForCurrentUser.appending(path: ".claude/projects", directoryHint: .isDirectory)
        let folders = (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var current: [URL: (modified: Date, working: Bool)] = [:]
        for folder in folders {
            let sessions = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for session in sessions where session.pathExtension == "jsonl" {
                guard let modified = try? session.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      -modified.timeIntervalSinceNow < Self.staleAfter else { continue }
                if let known = seen[session], known.modified == modified {
                    current[session] = known
                } else {
                    current[session] = (modified, Self.isWorking(session))
                }
            }
        }
        seen = current
        return current.values.contains { $0.working }
    }

    private static func isWorking(_ session: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: session) else { return false }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd() else { return false }
        // Usually the first read is enough; one entry can run to megabytes.
        for length: UInt64 in [64 << 10, 1 << 20, 8 << 20] {
            guard (try? file.seek(toOffset: size > length ? size - length : 0)) != nil,
                  let tail = try? file.read(upToCount: Int(length)) else { return false }
            if let working = ClaudeSession.isWorking(tail: tail) { return working }
            if size <= length { break }
        }
        return false
    }

    private static func isOpen() -> Bool {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").isEmpty { return true }
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var buffer = [CChar](repeating: 0, count: 4096)
        return pids.prefix(max(0, Int(count))).contains { pid in
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
            let path = String(cString: buffer)
            return path.hasSuffix("/claude") || path.contains("/claude/versions/")
        }
    }
}
