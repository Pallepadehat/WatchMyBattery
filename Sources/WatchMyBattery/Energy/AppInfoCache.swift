import AppKit
import BatteryKit
import SwiftUI

/// Names, icons and colours of what gets a slice (apps, programs that aren't apps, and parts of macOS), looked up once
/// per process.
@MainActor
struct AppInfoCache {
    struct Info {
        let name: String
        let bundleIdentifier: String?
        let icon: NSImage
        let tint: Color
        var kind: AppUsage.Kind = .app
        var isCommand = false
        var detail: String? = nil
    }

    /// `nil` marks a process with no slice of its own: it stays in Display & System.
    private var cache: [pid_t: Info?] = [:]

    mutating func info(for pid: pid_t) -> Info? {
        if let cached = cache[pid] { return cached }
        let info = lookUp(pid)
        cache[pid] = .some(info)
        return info
    }

    mutating func forget(except pids: Set<pid_t>) {
        if cache.count > pids.count * 2 + 32 { cache = cache.filter { pids.contains($0.key) } }
    }

    private mutating func lookUp(_ pid: pid_t) -> Info? {
        guard pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        if let app = NSRunningApplication(processIdentifier: pid) {
            guard let name = app.localizedName, let icon = app.icon else { return nil }
            let tint = IconTint.color(of: icon, for: app.bundleIdentifier ?? "name:" + name)
            // Finder, the Dock and the like: part of macOS, with their own icons, but not to be quit.
            if Self.alwaysRunning.contains(app.bundleIdentifier ?? "") {
                return Info(name: name, bundleIdentifier: app.bundleIdentifier, icon: icon, tint: tint, kind: .macOS)
            }
            if Self.isQuittable(app) { return Info(name: name, bundleIdentifier: app.bundleIdentifier, icon: icon, tint: tint) }
            // An agent of macOS's own (Control Center, Notification Center): one of its services, if it's a known one.
        }
        if let service = Self.service(pid) { return service }
        return Self.program(pid)
    }

    /// A part of macOS worth a slice of its own (see ``MacOSServices``).
    private static func service(_ pid: pid_t) -> Info? {
        guard let service = MacOSServices.service(forProcessNamed: ProcessName.of(pid)) else { return nil }
        let icon = service.icon
        return Info(
            name: service.name, bundleIdentifier: nil, icon: icon, tint: IconTint.color(of: icon, for: "service:" + service.name),
            kind: .macOS, detail: service.detail)
    }

    /// A program of yours that isn't an app: a command typed in a terminal or sent to the background from one, wherever
    /// it lives, or one running by itself that isn't part of macOS (Docker's engine, a VM, `ollama serve`, a Homebrew
    /// service). One inside an app's bundle, or named like an installed app, takes that app's icon ("Docker"); others
    /// get the icon of the app they run in, with a terminal badge, or macOS's plain icon for a program. Other users' processes, and
    /// macOS's own that aren't a known service, stay in Display & System.
    private static func program(_ pid: pid_t) -> Info? {
        guard owner(of: pid) == getuid(), let path = ProcessName.path(of: pid),
            Ownership.isCommand(pid) || Ownership.isStartedByAnother(pid) || !isPartOfMacOS(path)
        else { return nil }
        if let bundle = enclosingApp(of: path) {
            let name = FileManager.default.displayName(atPath: bundle).replacingOccurrences(of: ".app", with: "")
            let icon = NSWorkspace.shared.icon(forFile: bundle)
            return Info(
                name: name, bundleIdentifier: nil, icon: icon, tint: IconTint.color(of: icon, for: "name:" + name), kind: .program)
        }
        guard let name = CommandName.of(pid), !name.isEmpty else { return nil }
        if let icon = InstalledApps.icon(forCommand: name) {
            return Info(name: name, bundleIdentifier: nil, icon: icon, tint: IconTint.color(of: icon, for: "name:" + name), kind: .program)
        }
        // No icon of its own: the icon of the terminal (or editor) it runs in, which says where to find it, or macOS's own
        // for a program, as Finder shows it.
        let host = NSRunningApplication(processIdentifier: Ownership.responsiblePID(of: pid))
        let hosted = host.flatMap { $0.processIdentifier != pid && $0.activationPolicy == .regular ? $0 : nil }
        return Info(
            name: name, bundleIdentifier: nil, icon: hosted?.icon ?? NSWorkspace.shared.icon(forFile: path), tint: ProgramTint.color(for: name),
            kind: .program, isCommand: hosted != nil, detail: hosted?.localizedName.map { String(localized: "Running in \($0). Quit stops it, like Ctrl-C.") })
    }

    private static func owner(of pid: pid_t) -> uid_t? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
        return info.pbsi_uid
    }

    /// Where macOS keeps its own programs. `/usr/local` is yours (Homebrew on Intel, and other installers).
    private static func isPartOfMacOS(_ path: String) -> Bool {
        if path.hasPrefix("/usr/local/") { return false }
        return ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/", "/private/var/", "/Library/Developer/"]
            .contains { path.hasPrefix($0) }
    }

    /// `/Applications/Docker.app/Contents/MacOS/com.docker.backend` → `/Applications/Docker.app`: the outermost app.
    private static func enclosingApp(of path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    /// Apps you see and can quit: ones in the Dock, and menu bar apps that aren't part of macOS.
    private static func isQuittable(_ app: NSRunningApplication) -> Bool {
        let bundleID = app.bundleIdentifier ?? ""
        if alwaysRunning.contains(bundleID) { return false }
        switch app.activationPolicy {
        case .regular: return true
        case .accessory: return !bundleID.hasPrefix("com.apple.")
        default: return false
        }
    }

    /// Parts of macOS that would come straight back (or shouldn't go).
    private static let alwaysRunning: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systemuiserver",
        "com.apple.controlcenter", "com.apple.WindowManager",
    ]
}
