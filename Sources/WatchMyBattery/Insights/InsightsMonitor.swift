import AppKit
import BatteryKit
import Observation

/// Things worth acting on, at the right moment: a Mac using more power than
/// usual, and a new app among the hungriest. Each shows in the panel, and as a
/// notification if it's turned on in Settings › Notifications.
///
/// It adds no sampling of its own: the checks run after each of the history's
/// samples (every five minutes, on battery only), and when the panel opens.
@Observable
final class InsightsMonitor {
    private(set) var unusualDrain: UnusualDrain?
    private(set) var newApps: [BatteryHistory.AppEnergy] = []
    /// "More than usual" was dismissed in the panel, until the next charge.
    private(set) var isUnusualDrainDismissed = false

    @ObservationIgnored private weak var model: AppModel?
    /// "More than usual" is sent at most once a charge.
    @ObservationIgnored private var isUnusualDrainNotified = false
    @ObservationIgnored private var wasPluggedIn: Bool?

    func start(model: AppModel) {
        self.model = model
        model.history.didRecordSample = { [weak self] in self?.checkHistory() }
        observe()
        checkHistory()
    }

    /// The panel opened: time has passed since the last sample, so have another look.
    func refresh() {
        checkHistory()
    }

    // MARK: - Dismissing, from the panel

    func dismissUnusualDrain() {
        isUnusualDrainDismissed = true
    }

    /// Never shows this app as new again.
    func dismissNewApp(_ key: String) {
        model?.history.markDismissedAsNew(key)
        newApps.removeAll { $0.id == key }
    }

    // MARK: - Watching

    private func observe() {
        guard let model else { return }
        let isPluggedIn = withObservationTracking {
            // Read for the tracking: turning insights (or the history) on or off means another look.
            _ = model.settings.features
            return model.battery.snapshot.isPluggedIn
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }

        if isPluggedIn, wasPluggedIn == false { didPlugIn() }
        wasPluggedIn = isPluggedIn
        if !model.settings.isOn(.insights) { checkHistory() }
    }

    /// Charging again: every insight starts over.
    private func didPlugIn() {
        isUnusualDrainNotified = false
        isUnusualDrainDismissed = false
        unusualDrain = nil
    }

    // MARK: - More than usual, and new apps

    private func checkHistory() {
        guard let model, model.settings.isOn(.insights) else {
            if unusualDrain != nil { unusualDrain = nil }
            if !newApps.isEmpty { newApps = [] }
            return
        }
        let snapshot = model.battery.snapshot
        let history = model.history.history
        let profile = model.history.profile
        let settings = model.settings

        let drain = snapshot.hasBattery && !snapshot.isPluggedIn ? UsualDrainCheck.check(history: history, profile: profile) : nil
        if drain != unusualDrain { unusualDrain = drain }
        // Once a charge, and not once it's been dismissed in the panel.
        if let drain, settings.notifiesAboutUnusualDrain, !isUnusualDrainNotified, !isUnusualDrainDismissed {
            isUnusualDrainNotified = true
            let running = drain.cause.flatMap(runningApp)
            Task { await model.notifier.notifyUnusualDrain(drain, cause: running) }
        }

        // Hidden apps aren't pointed out here either.
        let fresh = NewAppCheck.newApps(history: history, profile: profile).filter { !settings.isExcluded(bundleIdentifier: $0.app.bundleIdentifier) }
        let shown = fresh.filter { profile.apps[$0.id]?.dismissedAsNew == nil }
        if shown != newApps { newApps = shown }
        if settings.notifiesAboutNewApps {
            for app in fresh where profile.apps[app.id]?.notifiedAsNew == nil && profile.apps[app.id]?.dismissedAsNew == nil {
                model.history.markNotifiedAsNew(app.id)
                let running = runningApp(app.app)
                Task { await model.notifier.notifyNewApp(app.app, running: running) }
            }
        }
    }

    private func runningApp(_ app: BatteryHistory.AppIdentity) -> NSRunningApplication? {
        guard let bundleIdentifier = app.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first { !$0.isTerminated }
    }

    #if DEBUG
        /// Shows made-up insights, for previews.
        func preview(unusualDrain: UnusualDrain?, newApps: [BatteryHistory.AppEnergy]) {
            self.unusualDrain = unusualDrain
            self.newApps = newApps
        }
    #endif
}
