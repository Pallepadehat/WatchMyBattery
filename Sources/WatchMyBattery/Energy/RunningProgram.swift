import AppKit

/// Something to quit: an app, asked the way its Quit menu item would, or a program that isn't one, sent the signal
/// Ctrl-C or `kill` would send. Remembers when the process started, as process IDs get reused.
struct RunningProgram {
    let pid: pid_t
    private let app: NSRunningApplication?
    private let started: UInt64?

    init?(pid: pid_t, isApp: Bool) {
        self.pid = pid
        if isApp {
            guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
            self.app = app
            started = nil
        } else {
            guard let started = Self.startTime(of: pid) else { return nil }
            app = nil
            self.started = started
        }
    }

    var isTerminated: Bool {
        if let app { return app.isTerminated }
        return Self.startTime(of: pid) != started
    }

    /// Quit, letting it tidy up: an app may ask about unsaved changes, a program gets SIGTERM. A command that leads its
    /// own process group (one typed at a shell does) is stopped along with what it started, like Ctrl-C would.
    func terminate() -> Bool {
        if let app { return app.terminate() }
        return signal(SIGTERM)
    }

    /// Quit straight away, losing unsaved work.
    func forceTerminate() -> Bool {
        if let app { return app.forceTerminate() }
        return signal(SIGKILL)
    }

    private func signal(_ signal: Int32) -> Bool {
        guard !isTerminated else { return true }
        if getpgid(pid) == pid { return killpg(pid, signal) == 0 }
        return kill(pid, signal) == 0
    }

    /// Whether the process is still there (as any process: an app or not).
    static func isRunning(_ pid: pid_t) -> Bool {
        if let app = NSRunningApplication(processIdentifier: pid) { return !app.isTerminated }
        return startTime(of: pid) != nil
    }

    private static func startTime(of pid: pid_t) -> UInt64? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_status != SZOMB else { return nil }
        return info.pbi_start_tvsec &* 1_000_000 &+ info.pbi_start_tvusec
    }
}
