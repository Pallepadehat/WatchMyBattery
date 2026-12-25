import AppKit
import BatteryKit
import SwiftUI

/// The Settings window. A menu bar app has no Settings menu item to hang a
/// SwiftUI `Settings` scene from, so it's an ordinary window we manage.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        model.launchAtLogin.refresh()
        // Closing the window may not take the Sleep pane off screen as far as SwiftUI is concerned, so its list of
        // what's keeping the Mac awake is started and stopped with the window too.
        if model.settingsPane == .stats, model.statsTab == .sleep, model.settings.isOn(.sleep) { model.sleep.startReadingHolders(for: .settings) }
        if !window.isVisible { window.center() }
        ForegroundWindows.present(window)
        // Opened from the menu bar icon's menu, the menu is still closing and the app becoming a regular one takes a
        // moment, so a plain activate() was turned down and the window opened behind every other one. Ask again once
        // the menu has gone.
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window, window.isVisible else { return }
            ForegroundWindows.present(window)
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let window { ForegroundWindows.windowWillClose(window) }
        model.sleep.stopReadingHolders(for: .settings)
    }

    private func makeWindow() -> NSWindow {
        let controller = NSHostingController(rootView: SettingsView(model: model))
        // One size, like System Settings' own panes: long panes scroll rather than the window growing.
        controller.sizingOptions = []
        let window = NSWindow(contentViewController: controller)
        window.title = String(localized: "WatchMyBattery Settings")
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        var size = SettingsView.size
        #if DEBUG
            // `--tall-settings` opens it tall enough to see a whole pane at once, for screenshots.
            if CommandLine.arguments.contains("--tall-settings") { size.height = 900 }
        #endif
        window.setContentSize(size)
        window.contentMinSize = size
        window.contentMaxSize = size
        window.isReleasedWhenClosed = false
        window.delegate = self
        return window
    }
}
