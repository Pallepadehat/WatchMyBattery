import Darwin
import Foundation

/// One process's share of an app's power.
public struct ProcessEnergy: Sendable, Equatable, Identifiable {
    public let pid: pid_t
    /// "Google Chrome Helper (Renderer)": the executable's name, which for helpers says what they do.
    public let name: String
    public let watts: Double
    /// The app's own process, rather than one it started.
    public let isApp: Bool
    /// Worked out from its CPU time, as its energy can't be read (one of macOS's or another user's).
    public let isEstimated: Bool

    public init(pid: pid_t, name: String, watts: Double, isApp: Bool, isEstimated: Bool = false) {
        self.pid = pid
        self.name = name
        self.watts = watts
        self.isApp = isApp
        self.isEstimated = isEstimated
    }

    public var id: pid_t { pid }

    /// Its name under its app's, without repeating the app: "Helper (Renderer)" for "Google Chrome Helper (Renderer)"
    /// under Google Chrome, which keeps the part that tells the helpers apart. The app's own process, and one named
    /// for something else (`cloudflared`), keep their names.
    public func shortName(inApp appName: String) -> String {
        guard !appName.isEmpty, name.hasPrefix(appName) else { return name }
        let rest = name.dropFirst(appName.count).trimmingCharacters(in: Self.separators)
        // "Safari" in "SafariBookmarksSyncAgent" is the start of a word, not the app's name.
        guard let first = name.dropFirst(appName.count).first, !first.isLetter, !rest.isEmpty else { return name }
        return rest
    }

    private static let separators = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–_."))
}

/// A process's name from its executable's path, which isn't cut short at 16 or 32 characters like `proc_name`'s.
public enum ProcessName {
    public static func of(_ pid: pid_t) -> String {
        if let path = path(of: pid), let name = path.split(separator: "/").last, !name.isEmpty { return String(name) }
        var short = [CChar](repeating: 0, count: 64)
        proc_name(pid, &short, UInt32(short.count))
        let name = String(decoding: short.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return name.isEmpty ? "\(pid)" : name
    }

    /// The process's executable, in full; `nil` when it may not be read.
    public static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
