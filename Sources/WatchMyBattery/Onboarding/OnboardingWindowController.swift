import AppKit
import SwiftUI

/// The welcome tour's window: borderless, so the tour's own rounded glass is the whole window, and draggable by its
/// background. Like Settings, the app steps forward while it's open, so it can take focus.
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show(at step: OnboardingView.Step = .welcome) {
        // A fresh tour every time, starting with its opening.
        window?.close()
        let window = makeWindow(at: step)
        self.window = window
        window.center()
        ForegroundWindows.present(window)
    }

    private func finish() {
        close()
        model.showPanel()
    }

    private func close() {
        model.settings.hasCompletedOnboarding = true
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        if let window { ForegroundWindows.windowWillClose(window) }
        window = nil
    }

    private func makeWindow(at step: OnboardingView.Step) -> NSWindow {
        let view = OnboardingView(
            model: model, startingAt: step, finish: { [weak self] in self?.finish() }, close: { [weak self] in self?.close() })
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = []
        let window = CardWindow(contentViewController: controller, title: String(localized: "Welcome to WatchMyBattery"))
        window.setContentSize(OnboardingIntro<EmptyView, EmptyView>.size)
        window.delegate = self
        return window
    }
}

/// A borderless window for a rounded card of its own (the welcome tour, What's New): transparent around the card,
/// draggable by its background, and still able to take key focus for its controls.
final class CardWindow: NSWindow {
    convenience init(contentViewController: NSViewController, title: String) {
        self.init(contentRect: .zero, styleMask: [.borderless, .fullSizeContentView], backing: .buffered, defer: false)
        self.contentViewController = contentViewController
        self.title = title
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
