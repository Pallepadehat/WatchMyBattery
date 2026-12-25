import AppKit
import BatteryKit

/// WatchMyBattery lives in the menu bar: no Dock icon, no main window.
/// (`LSUIElement` is set in the build settings.)
///
/// It's a plain AppKit app rather than a SwiftUI `App`, because everything
/// hangs off an `NSStatusItem` and a custom panel, which need more control
/// than `MenuBarExtra` gives.
@main
enum WatchMyBatteryApp {
    static func main() {
        #if DEBUG
            PreviewRenderer.runIfRequested()
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel(settings: .forLaunch())
    private var statusItem: StatusItemController?
    private var accessoryCard: AccessoryCardController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainMenu.install()
        statusItem = StatusItemController(model: model)
        model.showPanel = { [weak self] in self?.statusItem?.showPanel() }
        model.togglePanel = { [weak self] in self?.statusItem?.togglePanel() }
        let accessoryCard = AccessoryCardController(model: model) { [weak self] in self?.statusItem?.iconFrame }
        self.accessoryCard = accessoryCard
        model.showAccessoryCard = { [weak accessoryCard] in accessoryCard?.show($0) }
        model.start()
        #if DEBUG
            if openForDebugging() { return }
        #endif
        if LaunchOptions.showsPanel {
            // Give the menu bar a moment to place the icon, so the panel lines up under it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.statusItem?.showPanel() }
            return
        }
        // Once the menu bar has placed the icon, so the panel the setup opens at the end lines up under it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            // For someone new, this only marks the notes seen: the setup covers them.
            self.model.showWhatsNewIfDue()
            if !self.model.settings.hasCompletedOnboarding {
                self.model.settings.startWithEverydayFeatures()
                self.model.openOnboarding()
            }
        }
    }

    #if DEBUG
        /// Debug launch arguments that open one window or card straight away, for working on it. Returns `true` when
        /// one did, so the usual first-launch flow (the setup, What's New) stays out of the way.
        private func openForDebugging() -> Bool {
            // `--reset-onboarding`: as on a first launch, so the setup opens below, as it would for someone new.
            if LaunchOptions.contains("--reset-onboarding") { model.settings.hasCompletedOnboarding = false }
            if LaunchOptions.contains("--show-settings") {
                // `--settings-pane updates` (say) opens that pane.
                let pane = LaunchOptions.value(after: "--settings-pane")
                // `--history-app com.apple.Safari` opens that app's page in Settings › Stats.
                model.historyApp = LaunchOptions.value(after: "--history-app")
                model.openSettings(named: pane)
                // `--check-now` presses Check Now, once Sparkle is ready (with `--start-updater`).
                if LaunchOptions.contains("--check-now") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.model.updater.checkNow() }
                }
                return true
            }
            if LaunchOptions.contains("--show-onboarding") {
                // `--onboarding-step 3` opens it at that step.
                let step = LaunchOptions.value(after: "--onboarding-step").flatMap { Int($0) }.flatMap(OnboardingView.Step.init(rawValue:))
                model.openOnboarding(at: step ?? .welcome)
                return true
            }
            if LaunchOptions.contains("--show-whats-new") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.model.openWhatsNew() }
                return true
            }
            if LaunchOptions.contains("--edit-panel") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.model.editPanel() }
                return true
            }
            if LaunchOptions.contains("--show-accessory-card") {
                // Slides in the card for the first headphones (add `--pretend-accessories` for made-up ones).
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    if let headphones = self.model.accessories.accessories.first(where: { $0.kind.isAudio }) {
                        self.model.showAccessoryCard(headphones)
                    }
                }
                return true
            }
            return false
        }
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

    /// A `watchmybattery://` link: from a widget, or a script.
    func application(_ application: NSApplication, open urls: [URL]) {
        // Once the menu bar has placed the icon, when the link is what launched the app.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { urls.forEach(self.model.open) }
    }

    /// Opening the app again (from Finder or Spotlight) shows the panel, since there's no window to bring forward.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusItem?.showPanel()
        return false
    }
}
