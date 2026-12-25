import AppKit
import BatteryKit
import Observation

/// Owns the app's long-lived pieces and the actions that span them.
@Observable
final class AppModel {
    let settings: AppSettings
    let battery = BatteryMonitor()
    let usage = AppUsageMonitor()
    let updater = Updater()
    let launchAtLogin = LaunchAtLogin()
    let notifier = LowBatteryNotifier()
    let lowPowerMode = LowPowerMode()
    let history: HistoryRecorder
    let insights = InsightsMonitor()
    let accessories = AccessoryMonitor()
    let chargeLimit = ChargeLimit()
    let sleep = SleepMonitor()
    let powerDraw = PowerDrawMonitor()
    let chime = ChargingChime()
    let rules = RuleRunner()
    @ObservationIgnored let widgets = WidgetPublisher()
    @ObservationIgnored let weeklySummary = WeeklySummaryScheduler()

    /// Opens the panel under the menu bar icon (set up by the app delegate).
    @ObservationIgnored var showPanel: () -> Void = {}
    /// Opens the panel, or closes it if it's open: what the keyboard shortcut does.
    @ObservationIgnored var togglePanel: () -> Void = {}
    /// Slides in the AirPods card for these headphones (set up by the app delegate).
    @ObservationIgnored var showAccessoryCard: (Accessory) -> Void = { _ in }

    /// macOS wouldn't take the panel's keyboard shortcut, most likely because another app has it.
    private(set) var isPanelShortcutTaken = false

    /// The pane Settings shows.
    var settingsPane: SettingsPane? = .stats
    /// The tab Settings › Stats shows.
    var statsTab: StatsTab = .usage

    /// An app for Settings › Stats › Usage to open, set from the panel; the pane takes it once it's there.
    var historyApp: String?

    /// The panel is on screen, so its animations may run.
    private(set) var isPanelOpen = false

    /// The panel shows its editor (``PanelEditor``) instead of its content, until Done or until it closes.
    var isEditingPanel = false

    /// The tallest the panel's card may be: the room between the menu bar and the bottom of the screen it opens on.
    /// Past that, its middle scrolls, with the header and the menu items staying put.
    var panelMaxHeight: CGFloat = .infinity

    /// macOS's own battery is in the menu bar too; `nil` when we can't tell. Read each time the panel opens.
    private(set) var isBuiltInBatteryShown: Bool?

    /// "Two batteries in your menu bar?": only while there are two, and until it's dismissed.
    var showsReplaceTip: Bool {
        settings.showsReplaceTip && isBuiltInBatteryShown != false
    }

    @ObservationIgnored private var workspaceTokens: [any NSObjectProtocol] = []

    @ObservationIgnored private lazy var settingsWindow = SettingsWindowController(model: self)
    @ObservationIgnored private lazy var onboardingWindow = OnboardingWindowController(model: self)
    @ObservationIgnored private lazy var whatsNewWindow = WhatsNewWindowController(model: self)

    /// The running app's model, for Shortcuts actions that act on it (Low Power Mode, the forecast).
    static weak var shared: AppModel?

    init(settings: AppSettings = AppSettings(), history: HistoryRecorder? = nil) {
        self.settings = settings
        #if DEBUG
            // Every period of a made-up history, but never by changing the real app's settings.
            if LaunchOptions.pretendsHistory, LaunchOptions.isIsolated { settings.historyRetention = .year }
        #endif
        // Opened with the chosen retention, as opening it already lets go of anything older.
        self.history = history ?? HistoryRecorder(retention: settings.historyRetention.interval)
        battery.willEstimate = { [weak self] raw in self?.history.record(raw) }
        battery.estimator = { [weak self] raw in self?.estimate(for: raw) ?? .init() }
    }

    // MARK: - Lifecycle

    func start() {
        Self.shared = self
        battery.start()
        updater.start()
        notifier.start(model: self)
        chime.start(model: self)
        history.start(model: self)
        insights.start(model: self)
        accessories.onArrival = { [weak self] accessory in
            guard let self, settings.showsAccessoryCard else { return }
            showAccessoryCard(accessory)
        }
        accessories.includesDevices = settings.showsDevices
        followFeatures()
        chargeLimit.start(model: self)
        sleep.start(model: self)
        rules.start(model: self)
        weeklySummary.start(model: self)
        lowPowerMode.checkSupport()
        usage.excludedApps = Set(settings.excludedApps)
        GlobalHotkey.shared.action = { [weak self] in self?.togglePanel() }
        registerPanelShortcut()
        widgets.start(model: self)
        watchWhatEstimatesDependOn()
    }

    /// The app is quitting: save what's left to save.
    func stop() {
        history.flush()
    }

    // MARK: - Panel

    /// The panel is open: start measuring which apps use energy.
    func panelDidOpen() {
        isPanelOpen = true
        usage.maximumApps = settings.maximumApps
        usage.excludedApps = Set(settings.excludedApps)
        usage.start()
        battery.refreshHealthIfNeeded()
        insights.refresh()
        refreshBuiltInBatteryShown()
        accessories.includesDevices = settings.showsDevices
        accessories.refresh()
        chargeLimit.refresh()
        if settings.isOn(.sleep) { sleep.startReadingHolders(for: .panel) }
        // The suggestion to turn on Low Power Mode comes back after a charge.
        if battery.snapshot.isPluggedIn { lowPowerMode.isSuggestionDismissed = false }
    }

    /// Opens the panel, ready to be rearranged.
    func editPanel() {
        isEditingPanel = true
        showPanel()
    }

    func panelDidClose() {
        isPanelOpen = false
        usage.stop()
        sleep.stopReadingHolders(for: .panel)
    }

    /// Whether macOS's own battery is in the menu bar too: read when the panel opens, and by the setup.
    func refreshBuiltInBatteryShown() {
        let shown = Self.readBuiltInBatteryShown()
        if shown != isBuiltInBatteryShown { isBuiltInBatteryShown = shown }
    }

    /// Control Center's own setting for its battery (see ``ControlCenterBattery``). Reading it is one preferences
    /// lookup, done when the panel opens rather than watched, as nothing needs it in between.
    private static func readBuiltInBatteryShown() -> Bool? {
        let domain = ControlCenterBattery.domain as CFString
        // Control Center changes it from its own process, so drop what's cached first.
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        let value = CFPreferencesCopyValue(ControlCenterBattery.key as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return ControlCenterBattery.isShownInMenuBar(flags: value as? Int)
    }

    // MARK: - Features

    /// Accessories are only listened for while they're on. The other monitors look at the features themselves.
    private func followFeatures() {
        let isOn = withObservationTracking {
            settings.isOn(.accessories)
        } onChange: { [weak self] in
            Task { @MainActor in self?.followFeatures() }
        }
        if isOn { accessories.start() } else { accessories.stop() }
    }

    // MARK: - Windows and links

    /// `watchmybattery://panel`, `watchmybattery://history` or `watchmybattery://settings/rules`: what the widgets
    /// open when clicked, and a way in for scripts.
    func open(_ url: URL) {
        guard url.scheme == "watchmybattery" else { return }
        switch url.host() {
        case "history": openHistory()
        case "settings": openSettings(named: url.pathComponents.dropFirst().first)
        default: showPanel()
        }
    }

    /// The setup: on first launch, and from Settings › General.
    func openOnboarding(at step: OnboardingView.Step = .welcome) {
        onboardingWindow.show(at: step)
    }

    #if DEBUG
        /// Forgets the setup was seen, as on a first launch, and opens it from the start: for working on it. Debug
        /// builds only (the menu bar icon's menu, or `--reset-onboarding`).
        func resetOnboarding() {
            settings.hasCompletedOnboarding = false
            openOnboarding()
        }
    #endif

    /// After an update, What's New for every release since the last one seen, once. Someone new gets the setup
    /// instead, which covers it all, so the notes of the version they started on are marked seen.
    /// So are the ones that came while it was turned off: turning it back on starts with the next update.
    func showWhatsNewIfDue() {
        guard let current = ReleaseVersion.running else { return }
        let lastSeen = settings.whatsNewSeenVersion.flatMap(ReleaseVersion.init) ?? ReleaseNotes.lastVersionWithoutWhatsNew
        // Marked before it's shown, so it never shows twice, even if the app quits with it open.
        if lastSeen < current { settings.whatsNewSeenVersion = current.description }
        guard settings.hasCompletedOnboarding, settings.showsWhatsNew else { return }
        whatsNewWindow.show(ReleaseNotes.due(lastSeen: lastSeen, current: current))
    }

    /// What's New for the newest notes, whatever was seen: from Settings › Updates (and `--show-whats-new`, for working
    /// on it).
    func openWhatsNew() {
        whatsNewWindow.show(Array(ReleaseNotes.all.prefix(1)))
    }

    func openSettings(_ pane: SettingsPane? = nil, tab: StatsTab? = nil) {
        if let pane { settingsPane = pane }
        if let tab {
            statsTab = tab
            // A link to a part that's off goes to where it's turned on.
            if !tab.isShown(with: settings.features) { settingsPane = .features }
        } else if pane == nil, settingsPane?.isShown(with: settings.features) == false {
            settingsPane = .general
        }
        settingsWindow.show()
    }

    /// Settings by name (``SettingsPane/named(_:)``), for links and the command line.
    func openSettings(named name: String?) {
        let found = SettingsPane.named(name)
        openSettings(found?.pane, tab: found?.tab)
    }

    /// Settings › Stats › Usage, at an app's own history when a key (``BatteryHistory/AppIdentity/key``) is given.
    func openHistory(app key: String? = nil) {
        historyApp = key
        openSettings(.stats, tab: .usage)
    }

    /// System Settings › Battery.
    func openBatterySettings() {
        SystemSettings.open(.battery)
    }

    /// System Settings › Control Center, where the built-in battery icon can be hidden.
    func openControlCenterSettings() {
        SystemSettings.open(.controlCenter)
    }

    // MARK: - Settings actions

    /// Saves the panel's keyboard shortcut and starts listening for it; `nil` removes it.
    func setPanelShortcut(_ hotkey: Hotkey?) {
        settings.panelShortcut = hotkey
        registerPanelShortcut()
    }

    /// Stops listening for the shortcut while a new one is being recorded, so pressing the old one records it rather than opening the panel.
    func pausePanelShortcut() {
        GlobalHotkey.shared.register(nil)
    }

    func registerPanelShortcut() {
        // An isolated run would take the real app's shortcut away from it.
        guard !LaunchOptions.isIsolated else { return }
        isPanelShortcutTaken = !GlobalHotkey.shared.register(settings.panelShortcut)
    }

    /// Turns Low Power Mode on or off, through the helper once it's allowed, or else after macOS asks for a password.
    func setLowPowerMode(_ on: Bool) {
        lowPowerMode.set(on)
    }

    /// Never give this app a slice again (from its slice's menu, or Settings).
    func exclude(_ app: AppUsage) {
        guard let bundleIdentifier = app.bundleIdentifier else { return }
        settings.exclude(bundleIdentifier: bundleIdentifier)
        usage.excludedApps = Set(settings.excludedApps)
    }

    func removeExclusion(_ bundleIdentifier: String) {
        settings.excludedApps.removeAll { $0 == bundleIdentifier }
        usage.excludedApps = Set(settings.excludedApps)
    }

    /// Keeps the hourly history this long from now on.
    func setHistoryRetention(_ retention: HistoryRetention) {
        settings.historyRetention = retention
        // Settings › History can't look further back than what's kept.
        settings.historyPeriod = settings.historyPeriod.limited(to: retention)
        history.setRetention(retention.interval)
    }

    /// Shows or hides iPhones and iPads with the accessories.
    func setShowsDevices(_ shows: Bool) {
        settings.showsDevices = shows
        accessories.includesDevices = shows
    }

    // MARK: - Estimates

    /// Why charging is paused or slow, when the panel can tell. It needs the panel's measurements (the Mac's power
    /// draw and the battery's readings), so it's only known while the panel is open. On battery there's nothing to
    /// say, and it returns before reading them, so the panel doesn't redraw each time they change.
    var chargingNote: ChargingNote? {
        guard battery.snapshot.isPluggedIn else { return nil }
        return ChargingNote.evaluate(
            snapshot: battery.snapshot, adapter: battery.adapter, systemWatts: usage.systemWatts, chargerWatts: usage.chargerWatts,
            readings: battery.readings)
    }

    /// Where the battery level is headed, on battery, and how long it should last: for the panel, the widgets and
    /// Shortcuts. Worked out whenever the battery, the history or the open apps change (see ``estimate(for:at:)``).
    var forecast: BatteryForecast? { battery.estimate.forecast }

    /// The numbers behind the panel's estimates, for the current moment.
    var estimates: Estimates {
        Estimates(snapshot: battery.snapshot, systemWatts: usage.systemWatts)
    }

    /// WatchMyBattery's own estimates for a reading from macOS: the forecast on battery, the time to the target while
    /// charging. They start from macOS's own time (`raw`'s), and replace it everywhere a time is shown unless Settings
    /// says otherwise. From the history already in memory: well under a millisecond.
    func estimate(for raw: BatterySnapshot, at now: Date = Date()) -> BatteryMonitor.Estimate {
        var estimate = BatteryMonitor.Estimate(replacesTime: settings.usesOwnTimeEstimates)
        switch raw.chargeState {
        case .discharging:
            estimate.forecast = ForecastModel.forecast(
                snapshot: raw, profile: history.profile, history: history.history, now: now, lowLevel: BatteryIcon.lowPercentage,
                session: openAppSession())
        case .charging:
            estimate.charge = ChargeTimeModel.estimate(snapshot: raw, history: history.history, curve: history.chargeCurve, now: now)
        case .charged, .notCharging:
            break
        }
        return estimate
    }

    /// The open app that usually sets the Mac's pace, from the history (``AppSession``): "with Xcode open".
    private func openAppSession() -> AppSession? {
        guard settings.recordsHistory else { return nil }
        let open = NSWorkspace.shared.runningApplications.lazy.filter { !$0.isTerminated }.compactMap(\.bundleIdentifier)
        return AppSession.choose(
            open: open, draws: history.appDraws, apps: history.profile.apps, usualWatts: history.usualWatts,
            pointsPerJoule: history.pointsPerJoule)
    }

    /// The estimates are worked out again when what they stand on changes: an app opening or quitting (the open app
    /// that sets the pace), the history (every five minutes on battery), or the setting. The battery's own changes
    /// already bring a new estimate.
    private func watchWhatEstimatesDependOn() {
        let center = NSWorkspace.shared.notificationCenter
        let reestimate: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.battery.rawSnapshot.isPluggedIn else { return }
                self.battery.reestimate()
            }
        }
        workspaceTokens = [
            center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main, using: reestimate),
            center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main, using: reestimate),
        ]
        watchEstimateInputs()
    }

    private func watchEstimateInputs() {
        withObservationTracking {
            _ = settings.usesOwnTimeEstimates
            _ = settings.recordsHistory
            _ = history.revision
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.battery.reestimate()
                self?.watchEstimateInputs()
            }
        }
    }
}
