import AppKit
import UniformTypeIdentifiers

/// Apps on this Mac, running or not: their names and icons, and choosing some from a panel.
enum InstalledApp {
    /// An app's name as Finder shows it, without ".app".
    static func name(atPath path: String) -> String {
        FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
    }

    /// An app's name from its bundle identifier; the identifier when it isn't installed.
    static func name(of bundleIdentifier: String) -> String {
        url(of: bundleIdentifier).map { name(atPath: $0.path) } ?? bundleIdentifier
    }

    /// An app's icon from its bundle identifier; `nil` when it isn't installed.
    static func icon(of bundleIdentifier: String) -> NSImage? {
        url(of: bundleIdentifier).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    /// Asks for one or more apps, and returns their bundle identifiers; none when it's cancelled.
    static func choose(prompt: String? = nil, message: String? = nil) -> [String] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if let prompt { panel.prompt = prompt }
        if let message { panel.message = message }
        guard panel.runModal() == .OK else { return [] }
        return panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
    }

    /// Whether a program is where macOS keeps its own. `/usr/local` is yours (Homebrew on Intel, and other installers).
    static func isPartOfMacOS(_ path: String) -> Bool {
        if path.hasPrefix("/usr/local/") { return false }
        return ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) }
    }

    private static func url(of bundleIdentifier: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }
}
