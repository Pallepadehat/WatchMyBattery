import AppKit
import BatteryKit
import SwiftUI
import UniformTypeIdentifiers

/// Icons and colours of apps in the history, which may not be running any more.
enum AppLook {
    struct Look {
        let icon: NSImage
        let tint: Color
    }

    @MainActor private static var cache: [String: Look] = [:]

    @MainActor static func of(_ app: BatteryHistory.AppIdentity) -> Look {
        if let look = cache[app.key] { return look }
        let look =
            if let icon = icon(for: app) {
                Look(icon: icon, tint: IconTint.color(of: icon, for: app.key))
            } else {
                Look(icon: NSWorkspace.shared.icon(for: .unixExecutable), tint: ProgramTint.color(for: app.name))
            }
        cache[app.key] = look
        return look
    }

    /// The app's own icon; for a part of macOS, a program that isn't an app, or an app that's since gone, the same
    /// icon the panel gives it; `nil` when there's none to find.
    @MainActor private static func icon(for app: BatteryHistory.AppIdentity) -> NSImage? {
        if let bundleIdentifier = app.bundleIdentifier, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        if let service = MacOSServices.all.first(where: { $0.name == app.name }) {
            return service.icon
        }
        return InstalledApps.icon(forCommand: app.name)
    }
}
