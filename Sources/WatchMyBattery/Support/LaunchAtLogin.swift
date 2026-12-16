import OSLog
import Observation
import ServiceManagement

/// Opens WatchMyBattery when you log in, through a login item that shows up
/// in System Settings › General › Login Items.
@Observable
final class LaunchAtLogin {
    private(set) var isEnabled = SMAppService.mainApp.status == .enabled

    /// Once it's been turned off in System Settings, macOS keeps the login item waiting until you allow it there
    /// again, so this opens the page with the switch rather than quietly staying off.
    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Logger.app.error("Couldn't change the login item: \(error.localizedDescription, privacy: .public)")
        }
        refresh()
        if enabled, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    /// The user may have changed it in System Settings since.
    func refresh() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}
