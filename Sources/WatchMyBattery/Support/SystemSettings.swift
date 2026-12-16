import AppKit

/// Opens pages of System Settings.
enum SystemSettings {
    enum Page: String {
        case battery = "x-apple.systempreferences:com.apple.Battery-Settings.extension"
        case controlCenter = "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"
        case displays = "x-apple.systempreferences:com.apple.Displays-Settings.extension"
    }

    static func open(_ page: Page) {
        open(page.rawValue)
    }

    /// System Settings › Notifications, at WatchMyBattery.
    static func openNotifications() {
        open("x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")
    }

    private static func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
    }
}
