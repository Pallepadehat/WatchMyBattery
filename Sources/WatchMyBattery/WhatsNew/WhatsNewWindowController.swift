import AppKit
import BatteryKit
import SwiftUI

/// What's New's window: the same borderless card as the welcome tour, sized to what it shows. Like Settings, the app
/// steps forward while it's open, so it can take focus.
final class WhatsNewWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show(_ releases: [ReleaseNotes]) {
        guard !releases.isEmpty else { return }
        window?.close()
        let view = WhatsNewView(model: model, releases: releases) { [weak self] in self?.window?.close() }
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = .preferredContentSize
        let window = CardWindow(contentViewController: controller, title: String(localized: "What's New in WatchMyBattery"))
        window.delegate = self
        self.window = window
        window.center()
        ForegroundWindows.present(window)
    }

    func windowWillClose(_ notification: Notification) {
        if let window { ForegroundWindows.windowWillClose(window) }
        window = nil
    }
}
