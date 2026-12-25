import BatteryKit
import Foundation
import Observation

/// The user's preferences, saved in `UserDefaults` as they change.
@Observable
final class AppSettings {
    // MARK: - Features

    /// What WatchMyBattery does beyond the battery itself (Settings › Features, and the setup). Changed through
    /// ``setFeature(_:_:)`` and ``apply(_:)``, which keep the panel along with it.
    private(set) var features: FeatureSet {
        didSet { defaults.set(features.savedOff, forKey: Key.featuresOff) }
    }

    func isOn(_ feature: AppFeature) -> Bool { features.isOn(feature) }

    func setFeature(_ feature: AppFeature, _ isOn: Bool) {
        var next = features
        next.set(feature, isOn)
        change(to: next)
    }

    func apply(_ kit: FeatureSet.Kit) { change(to: kit.features) }

    private func change(to next: FeatureSet) {
        let added = next.on.filter { !features.isOn($0) }
        features = next
        var layout = panelLayout
        layout.reveal(added)
        if layout != panelLayout { panelLayout = layout }
    }

    /// Someone new starts with the everyday features rather than all of them, whether or not they finish the setup.
    /// Does nothing once features have been chosen.
    func startWithEverydayFeatures() {
        guard defaults.object(forKey: Key.featuresOff) == nil else { return }
        apply(.everyday)
    }

    // MARK: - Menu bar

    var menuBarIconStyle: MenuBarIconStyle {
        didSet { defaults.set(menuBarIconStyle.rawValue, forKey: Key.menuBarIconStyle) }
    }

    /// The text beside the menu bar icon (or on its own, with ``MenuBarIconStyle/textOnly``).
    var menuBarLabel: MenuBarLabel {
        didSet { defaults.set(menuBarLabel.rawValue, forKey: Key.menuBarLabel) }
    }

    /// The battery style prints the percentage inside the battery.
    var showsPercentageInside: Bool {
        didSet { defaults.set(showsPercentageInside, forKey: Key.showsPercentageInside) }
    }

    /// Green while charging, yellow in Low Power Mode, red when low, instead of a monochrome icon.
    var usesColor: Bool {
        didSet { defaults.set(usesColor, forKey: Key.usesColor) }
    }

    /// A gentle animation in the menu bar icon and the panel's battery while charging.
    var showsChargingAnimation: Bool {
        didSet { defaults.set(showsChargingAnimation, forKey: Key.showsChargingAnimation) }
    }

    /// How the menu bar's battery moves while charging, for the last few percent, and while holding its charge.
    var chargingMotion: ChargingMotionStyle {
        didSet { defaults.set(chargingMotion.rawValue, forKey: Key.chargingMotion) }
    }

    var trickleMotion: TrickleMotionStyle {
        didSet { defaults.set(trickleMotion.rawValue, forKey: Key.trickleMotion) }
    }

    var holdingMotion: HoldingMotionStyle {
        didSet { defaults.set(holdingMotion.rawValue, forKey: Key.holdingMotion) }
    }

    /// The tip about hiding the built-in battery icon, until it's dismissed.
    var showsReplaceTip: Bool {
        didSet { defaults.set(showsReplaceTip, forKey: Key.showsReplaceTip) }
    }

    // MARK: - Panel

    /// A key combination that opens and closes the panel from any app; `nil` for none.
    var panelShortcut: Hotkey? {
        didSet {
            if let data = panelShortcut.flatMap({ try? JSONEncoder().encode($0) }) {
                defaults.set(data, forKey: Key.panelShortcut)
            } else {
                defaults.removeObject(forKey: Key.panelShortcut)
            }
        }
    }

    /// What the panel shows and in which order, as arranged in the panel itself. The switches in Settings for parts of
    /// the panel (``showsSleep`` and the like) read and change this too.
    var panelLayout: PanelLayout {
        didSet { savePanelLayout() }
    }

    var centerLabel: CenterLabel {
        didSet { defaults.set(centerLabel.rawValue, forKey: Key.centerLabel) }
    }

    /// How many apps get a slice of the battery.
    var maximumApps: Int {
        didSet { defaults.set(maximumApps, forKey: Key.maximumApps) }
    }

    /// Ask before quitting an app that was dragged out of the panel.
    var confirmsQuit: Bool {
        didSet { defaults.set(confirmsQuit, forKey: Key.confirmsQuit) }
    }

    /// Bundle identifiers of apps that never get a slice, so they can't be dragged out by accident.
    var excludedApps: [String] {
        didSet { defaults.set(excludedApps, forKey: Key.excludedApps) }
    }

    /// The panel gives display, graphics and macOS itself a slice of their own: the power no app accounts for.
    var showsSystemSlice: Bool {
        didSet { defaults.set(showsSystemSlice, forKey: Key.showsSystemSlice) }
    }

    /// The panel shows the battery's temperature, voltage and current, or one of the two rows they're on.
    var showsBatteryReadings: Bool {
        get { panelLayout.shows(.temperature) || panelLayout.shows(.voltage) }
        set {
            var layout = panelLayout
            layout.setShows(.temperature, newValue)
            layout.setShows(.voltage, newValue)
            panelLayout = layout
        }
    }

    /// The panel has the charge limit's control.
    var showsChargeLimit: Bool {
        get { panelLayout.shows(.chargeLimit) }
        set { panelLayout.setShows(.chargeLimit, newValue) }
    }

    /// The panel's history section is open.
    var showsHistory: Bool {
        didSet { defaults.set(showsHistory, forKey: Key.showsHistory) }
    }

    /// The panel's history shows the last day, or the last ten.
    var historyRange: HistoryRange {
        didSet { defaults.set(historyRange.rawValue, forKey: Key.historyRange) }
    }

    /// Insights ("More than usual", a new app) show in the panel.
    var showsInsights: Bool {
        get { panelLayout.shows(.insights) }
        set { panelLayout.setShows(.insights, newValue) }
    }

    /// The panel's level chart goes on past now, to where the battery is headed (see ``BatteryForecast``).
    var showsForecast: Bool {
        didSet { defaults.set(showsForecast, forKey: Key.showsForecast) }
    }

    /// Times are WatchMyBattery's own estimates (the time left from the forecast, as a range when it isn't sure, and
    /// the time to full from the charge curve) rather than macOS's, which follows the last few minutes alone.
    var usesOwnTimeEstimates: Bool {
        didSet { defaults.set(usesOwnTimeEstimates, forKey: Key.usesOwnTimeEstimates) }
    }

    /// The panel shows the last sleep and what's keeping the Mac awake.
    var showsSleep: Bool {
        get { panelLayout.shows(.sleep) }
        set { panelLayout.setShows(.sleep, newValue) }
    }

    // MARK: - Charging

    /// The limit to go back to once a one-off charge to 100% is done; 0 for none.
    var chargeLimitAfterTopUp: Int {
        didSet { defaults.set(chargeLimitAfterTopUp, forKey: Key.chargeLimitAfterTopUp) }
    }

    /// A chime when the charger is connected or disconnected.
    var playsChargingChime: Bool {
        didSet { defaults.set(playsChargingChime, forKey: Key.playsChargingChime) }
    }

    var chimeMoments: ChimeMoments {
        didSet { defaults.set(chimeMoments.rawValue, forKey: Key.chimeMoments) }
    }

    var chimeSound: ChimeSound {
        didSet { defaults.set(chimeSound.rawValue, forKey: Key.chimeSound) }
    }

    // MARK: - Accessories

    /// The panel lists connected accessories with a battery.
    var showsAccessories: Bool {
        get { panelLayout.shows(.accessories) }
        set { panelLayout.setShows(.accessories, newValue) }
    }

    /// A card slides in when AirPods or other headphones connect.
    var showsAccessoryCard: Bool {
        didSet { defaults.set(showsAccessoryCard, forKey: Key.showsAccessoryCard) }
    }

    var accessoryCardPosition: AccessoryCardPosition {
        didSet { defaults.set(accessoryCardPosition.rawValue, forKey: Key.accessoryCardPosition) }
    }

    /// Seconds the card stays, unless the pointer is over it.
    var accessoryCardDuration: Int {
        didSet { defaults.set(accessoryCardDuration, forKey: Key.accessoryCardDuration) }
    }

    /// iPhones and iPads that trust this Mac show with the accessories.
    var showsDevices: Bool {
        didSet { defaults.set(showsDevices, forKey: Key.showsDevices) }
    }

    // MARK: - Notifications

    /// Send a notification when the battery runs low.
    var notifiesWhenLow: Bool {
        didSet { defaults.set(notifiesWhenLow, forKey: Key.notifiesWhenLow) }
    }

    /// The percentages a low battery notification is sent at, highest first.
    var lowBatteryLevels: [Int] {
        didSet { defaults.set(lowBatteryLevels, forKey: Key.lowBatteryLevels) }
    }

    /// Send a notification when an app uses a lot of power for a while.
    var notifiesAboutRunawayApps: Bool {
        didSet { defaults.set(notifiesAboutRunawayApps, forKey: Key.notifiesAboutRunawayApps) }
    }

    /// Send a notification when the Mac uses clearly more power than usual for the time of day.
    var notifiesAboutUnusualDrain: Bool {
        didSet { defaults.set(notifiesAboutUnusualDrain, forKey: Key.notifiesAboutUnusualDrain) }
    }

    /// Send a notification when a new app is among the hungriest.
    var notifiesAboutNewApps: Bool {
        didSet { defaults.set(notifiesAboutNewApps, forKey: Key.notifiesAboutNewApps) }
    }

    /// A notification on Monday morning summing up the week before.
    var notifiesWeeklySummary: Bool {
        didSet { defaults.set(notifiesWeeklySummary, forKey: Key.notifiesWeeklySummary) }
    }

    /// The start of the last week the summary went out for, so it goes out once a week.
    var weeklySummarySentFor: Date? {
        didSet { defaults.set(weeklySummarySentFor, forKey: Key.weeklySummarySentFor) }
    }

    /// Send a notification when the battery's cells stay further apart at rest than a healthy battery's.
    var notifiesAboutCellBalance: Bool {
        didSet { defaults.set(notifiesAboutCellBalance, forKey: Key.notifiesAboutCellBalance) }
    }

    /// When the cell balance notification last went out, so it comes at most once a month.
    var cellBalanceNotifiedAt: Date? {
        didSet { defaults.set(cellBalanceNotifiedAt, forKey: Key.cellBalanceNotifiedAt) }
    }

    /// Send a notification when the battery has charged to ``chargedLevel``, to unplug it by hand.
    var notifiesWhenCharged: Bool {
        didSet { defaults.set(notifiesWhenCharged, forKey: Key.notifiesWhenCharged) }
    }

    var chargedLevel: Int {
        didSet { defaults.set(chargedLevel, forKey: Key.chargedLevel) }
    }

    /// Send a notification after waking when the Mac used clearly too much battery asleep.
    var notifiesAboutSleepDrain: Bool {
        didSet { defaults.set(notifiesAboutSleepDrain, forKey: Key.notifiesAboutSleepDrain) }
    }

    /// Send a notification when an app has kept the Mac awake on battery for ``keptAwakeHours``.
    var notifiesWhenKeptAwake: Bool {
        didSet { defaults.set(notifiesWhenKeptAwake, forKey: Key.notifiesWhenKeptAwake) }
    }

    var keptAwakeHours: Int {
        didSet { defaults.set(keptAwakeHours, forKey: Key.keptAwakeHours) }
    }

    static let keptAwakeHoursChoices = [2, 4, 8]

    /// Send a notification when an accessory's battery runs low.
    var notifiesWhenAccessoryLow: Bool {
        didSet { defaults.set(notifiesWhenAccessoryLow, forKey: Key.notifiesWhenAccessoryLow) }
    }

    /// The percentage an accessory notification is sent at.
    var accessoryLowBatteryLevel: Int {
        didSet { defaults.set(accessoryLowBatteryLevel, forKey: Key.accessoryLowBatteryLevel) }
    }

    // MARK: - History

    /// Keep a history of the battery level and the apps using it (measured every few minutes on battery).
    /// One of the ``features``.
    var recordsHistory: Bool {
        get { isOn(.history) }
        set { setFeature(.history, newValue) }
    }

    var historyRetention: HistoryRetention {
        didSet { defaults.set(historyRetention.rawValue, forKey: Key.historyRetention) }
    }

    /// How far back Settings › Stats › Usage looks.
    var historyPeriod: HistoryPeriod {
        didSet { defaults.set(historyPeriod.rawValue, forKey: Key.historyPeriod) }
    }

    // MARK: - Rules

    /// What to do by itself when the battery or the charger changes (Settings › Rules).
    var rules: [BatteryRule] {
        didSet { defaults.set(BatteryRule.encode(rules), forKey: Key.rules) }
    }

    // MARK: - First run

    /// The setup has been through (or closed). It's shown once, to everyone, from 0.4.0 on: updating from 0.3
    /// too, as the menu bar's settings changed.
    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }

    /// Open What's New after an update that brings something worth turning on. Off, updates come quietly; the notes
    /// are still behind Settings › Updates.
    var showsWhatsNew: Bool {
        didSet { defaults.set(showsWhatsNew, forKey: Key.showsWhatsNew) }
    }

    /// The version What's New was last shown for (or due for), so each release's notes show once; `nil` until the
    /// first launch of a version that has What's New.
    var whatsNewSeenVersion: String? {
        didSet { defaults.set(whatsNewSeenVersion, forKey: Key.whatsNewSeenVersion) }
    }

    // MARK: - Choices

    static let appCountRange = 1...4
    /// Levels a low battery notification can be sent at.
    static let lowBatteryChoices = [5, 10, 15, 20, 25, 30]
    /// Levels an accessory notification can be sent at.
    static let accessoryLowBatteryChoices = [10, 15, 20, 25, 30]
    /// Levels the "charged" notification can be sent at.
    static let chargedLevelChoices = [80, 85, 90, 95, 100]
    /// How long the AirPods card can stay, in seconds.
    static let accessoryCardDurations = [3, 5, 8, 12]

    /// What a setting starts as, and falls back to when what's saved isn't one of its choices.
    private enum Fallback {
        static let maximumApps = 4
        static let lowBatteryLevels = [20, 10]
        static let accessoryCardDuration = 5
        static let accessoryLowBatteryLevel = 20
        static let chargedLevel = 80
    }

    // MARK: - Init

    @ObservationIgnored private let defaults: UserDefaults

    /// The settings the app runs with: the user's, or fresh ones of its own in an isolated run (see ``LaunchOptions``).
    static func forLaunch() -> AppSettings {
        guard LaunchOptions.isIsolated, let defaults = UserDefaults(suiteName: LaunchOptions.isolatedDefaultsDomain) else {
            return AppSettings()
        }
        defaults.removePersistentDomain(forName: LaunchOptions.isolatedDefaultsDomain)
        let settings = AppSettings(defaults: defaults)
        // The setup and What's New would open on every isolated run; `--show-onboarding` and `--show-whats-new`
        // open them when they're wanted.
        settings.hasCompletedOnboarding = true
        settings.whatsNewSeenVersion = ReleaseVersion.running?.description
        return settings
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.registerDefaults(in: defaults)

        // Up to 0.8.1, only the history could be turned off as a whole, with a switch of its own.
        let legacyRecordsHistory = defaults.object(forKey: Key.legacyRecordsHistory) as? Bool
        if let off = defaults.stringArray(forKey: Key.featuresOff) {
            features = FeatureSet(savedOff: off)
        } else {
            features = FeatureSet(off: legacyRecordsHistory == false ? [.history] : [])
        }

        // Menu bar
        menuBarIconStyle = MenuBarIconStyle(rawValue: defaults.string(forKey: Key.menuBarIconStyle) ?? "") ?? .battery
        // Up to 0.3.3, one "percentage style" said whether the percentage was hidden, inside the battery or beside it.
        let legacyStyle = defaults.string(forKey: Key.legacyPercentageStyle)
        menuBarLabel = MenuBarLabel(rawValue: defaults.string(forKey: Key.menuBarLabel) ?? "") ?? (legacyStyle == "beside" ? .percentage : .none)
        showsPercentageInside = defaults.object(forKey: Key.showsPercentageInside) as? Bool ?? (legacyStyle == "inside")
        usesColor = defaults.bool(forKey: Key.usesColor)
        showsChargingAnimation = defaults.bool(forKey: Key.showsChargingAnimation)
        chargingMotion = ChargingMotionStyle(rawValue: defaults.string(forKey: Key.chargingMotion) ?? "") ?? .flow
        trickleMotion = TrickleMotionStyle(rawValue: defaults.string(forKey: Key.trickleMotion) ?? "") ?? .slowPulse
        holdingMotion = HoldingMotionStyle(rawValue: defaults.string(forKey: Key.holdingMotion) ?? "") ?? .breathing
        showsReplaceTip = defaults.bool(forKey: Key.showsReplaceTip)

        // Panel
        panelShortcut = defaults.data(forKey: Key.panelShortcut).flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) }
        let hasLegacyPanelSwitches = Self.legacyPanelSwitches.contains { defaults.object(forKey: $0.key) != nil }
        panelLayout = Self.savedPanelLayout(in: defaults)
        centerLabel = CenterLabel(rawValue: defaults.string(forKey: Key.centerLabel) ?? "") ?? .timeRemaining
        maximumApps = min(max(defaults.integer(forKey: Key.maximumApps), Self.appCountRange.lowerBound), Self.appCountRange.upperBound)
        confirmsQuit = defaults.bool(forKey: Key.confirmsQuit)
        excludedApps = defaults.stringArray(forKey: Key.excludedApps) ?? []
        showsSystemSlice = defaults.bool(forKey: Key.showsSystemSlice)
        showsHistory = defaults.bool(forKey: Key.showsHistory)
        historyRange = HistoryRange(rawValue: defaults.string(forKey: Key.historyRange) ?? "") ?? .day
        showsForecast = defaults.bool(forKey: Key.showsForecast)
        usesOwnTimeEstimates = defaults.bool(forKey: Key.usesOwnTimeEstimates)

        // Charging
        chargeLimitAfterTopUp = defaults.integer(forKey: Key.chargeLimitAfterTopUp)
        playsChargingChime = defaults.bool(forKey: Key.playsChargingChime)
        chimeMoments = ChimeMoments(rawValue: defaults.string(forKey: Key.chimeMoments) ?? "") ?? .pluggingInAndUnplugging
        chimeSound = ChimeSound(rawValue: defaults.string(forKey: Key.chimeSound) ?? "") ?? .watchMyBattery

        // Accessories
        showsAccessoryCard = defaults.bool(forKey: Key.showsAccessoryCard)
        accessoryCardPosition = AccessoryCardPosition(rawValue: defaults.string(forKey: Key.accessoryCardPosition) ?? "") ?? .belowIcon
        let duration = defaults.integer(forKey: Key.accessoryCardDuration)
        accessoryCardDuration = Self.accessoryCardDurations.contains(duration) ? duration : Fallback.accessoryCardDuration
        showsDevices = defaults.bool(forKey: Key.showsDevices)

        // Notifications
        notifiesWhenLow = defaults.bool(forKey: Key.notifiesWhenLow)
        lowBatteryLevels = ((defaults.array(forKey: Key.lowBatteryLevels) as? [Int]) ?? Fallback.lowBatteryLevels)
            .filter(Self.lowBatteryChoices.contains).sorted(by: >)
        notifiesAboutRunawayApps = defaults.bool(forKey: Key.notifiesAboutRunawayApps)
        notifiesAboutUnusualDrain = defaults.bool(forKey: Key.notifiesAboutUnusualDrain)
        notifiesAboutNewApps = defaults.bool(forKey: Key.notifiesAboutNewApps)
        notifiesWeeklySummary = defaults.bool(forKey: Key.notifiesWeeklySummary)
        weeklySummarySentFor = defaults.object(forKey: Key.weeklySummarySentFor) as? Date
        notifiesAboutCellBalance = defaults.bool(forKey: Key.notifiesAboutCellBalance)
        cellBalanceNotifiedAt = defaults.object(forKey: Key.cellBalanceNotifiedAt) as? Date
        notifiesWhenCharged = defaults.bool(forKey: Key.notifiesWhenCharged)
        let charged = defaults.integer(forKey: Key.chargedLevel)
        chargedLevel = Self.chargedLevelChoices.contains(charged) ? charged : Fallback.chargedLevel
        notifiesAboutSleepDrain = defaults.bool(forKey: Key.notifiesAboutSleepDrain)
        notifiesWhenKeptAwake = defaults.bool(forKey: Key.notifiesWhenKeptAwake)
        keptAwakeHours = defaults.integer(forKey: Key.keptAwakeHours)
        notifiesWhenAccessoryLow = defaults.bool(forKey: Key.notifiesWhenAccessoryLow)
        let accessoryLevel = defaults.integer(forKey: Key.accessoryLowBatteryLevel)
        accessoryLowBatteryLevel = Self.accessoryLowBatteryChoices.contains(accessoryLevel) ? accessoryLevel : Fallback.accessoryLowBatteryLevel

        // History, rules and first run
        historyRetention = HistoryRetention(rawValue: defaults.integer(forKey: Key.historyRetention)) ?? .twoWeeks
        historyPeriod = HistoryPeriod(rawValue: defaults.integer(forKey: Key.historyPeriod)) ?? .twoWeeks
        rules = BatteryRule.decode(defaults.data(forKey: Key.rules))
        hasCompletedOnboarding = defaults.bool(forKey: Key.hasCompletedOnboarding)
        showsWhatsNew = defaults.bool(forKey: Key.showsWhatsNew)
        whatsNewSeenVersion = defaults.string(forKey: Key.whatsNewSeenVersion)

        Self.forgetRetiredSettings(in: defaults)
        if legacyRecordsHistory != nil {
            defaults.set(features.savedOff, forKey: Key.featuresOff)
            defaults.removeObject(forKey: Key.legacyRecordsHistory)
        }
        if hasLegacyPanelSwitches {
            savePanelLayout()
            for (key, _) in Self.legacyPanelSwitches { defaults.removeObject(forKey: key) }
        }
        if legacyStyle != nil {
            defaults.set(menuBarLabel.rawValue, forKey: Key.menuBarLabel)
            defaults.set(showsPercentageInside, forKey: Key.showsPercentageInside)
            defaults.removeObject(forKey: Key.legacyPercentageStyle)
        }
    }

    /// What each setting is until it's changed. Settings missing here read as `false`, 0 or `nil`.
    private static func registerDefaults(in defaults: UserDefaults) {
        defaults.register(defaults: [
            Key.menuBarIconStyle: MenuBarIconStyle.battery.rawValue,
            Key.usesColor: true,
            Key.centerLabel: CenterLabel.timeRemaining.rawValue,
            Key.maximumApps: Fallback.maximumApps,
            Key.confirmsQuit: false,
            Key.showsChargingAnimation: true,
            Key.chargingMotion: ChargingMotionStyle.flow.rawValue,
            Key.trickleMotion: TrickleMotionStyle.slowPulse.rawValue,
            Key.holdingMotion: HoldingMotionStyle.breathing.rawValue,
            Key.excludedApps: [String](),
            Key.notifiesWhenLow: false,
            Key.lowBatteryLevels: Fallback.lowBatteryLevels,
            Key.showsHistory: true,
            Key.notifiesAboutRunawayApps: false,
            Key.historyRange: HistoryRange.day.rawValue,
            Key.notifiesAboutUnusualDrain: false,
            Key.notifiesAboutNewApps: false,
            Key.showsAccessoryCard: true,
            Key.accessoryCardPosition: AccessoryCardPosition.belowIcon.rawValue,
            Key.accessoryCardDuration: Fallback.accessoryCardDuration,
            Key.notifiesWhenAccessoryLow: false,
            Key.accessoryLowBatteryLevel: Fallback.accessoryLowBatteryLevel,
            Key.showsReplaceTip: true,
            Key.hasCompletedOnboarding: false,
            Key.showsSystemSlice: true,
            Key.chargeLimitAfterTopUp: 0,
            Key.notifiesWhenCharged: false,
            Key.chargedLevel: Fallback.chargedLevel,
            Key.playsChargingChime: false,
            Key.chimeMoments: ChimeMoments.pluggingInAndUnplugging.rawValue,
            Key.chimeSound: ChimeSound.watchMyBattery.rawValue,
            Key.notifiesAboutSleepDrain: false,
            Key.notifiesWhenKeptAwake: false,
            Key.keptAwakeHours: 4,
            Key.historyRetention: HistoryRetention.twoWeeks.rawValue,
            Key.historyPeriod: HistoryPeriod.twoWeeks.rawValue,
            Key.showsDevices: true,
            Key.showsForecast: true,
            Key.usesOwnTimeEstimates: true,
            Key.notifiesWeeklySummary: false,
            Key.notifiesAboutCellBalance: false,
            Key.showsWhatsNew: true,
        ])
    }

    /// Count This Mac (gone in 0.6.1) and Charge Before Meetings (gone in 0.7.1): forget what they kept.
    private static func forgetRetiredSettings(in defaults: UserDefaults) {
        for key in ["sharesUsageStats", "usageStatsID", "usageStatsSentAt", "warnsBeforeMeetings", "meetingWarningLead"] {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Panel layout

    /// Up to 0.8.0, parts of the panel had a switch each, and the order was fixed.
    private static let legacyPanelSwitches: [(key: String, items: [PanelItem])] = [
        ("showsBatteryReadings", [.temperature, .voltage]),
        ("showsChargeLimit", [.chargeLimit]),
        ("showsInsights", [.insights]),
        ("showsSleep", [.sleep]),
        ("showsAccessories", [.accessories]),
    ]

    /// The saved layout, or the one the switches from before there was one add up to.
    private static func savedPanelLayout(in defaults: UserDefaults) -> PanelLayout {
        if let order = defaults.stringArray(forKey: Key.panelOrder) {
            return PanelLayout(savedOrder: order, savedHidden: defaults.stringArray(forKey: Key.panelHidden) ?? [])
        }
        var layout = PanelLayout.standard
        for (key, items) in legacyPanelSwitches where defaults.object(forKey: key) != nil && !defaults.bool(forKey: key) {
            for item in items { layout.setShows(item, false) }
        }
        return layout
    }

    private func savePanelLayout() {
        defaults.set(panelLayout.savedOrder, forKey: Key.panelOrder)
        defaults.set(panelLayout.savedHidden, forKey: Key.panelHidden)
    }

    // MARK: - Menu bar text and hidden apps

    /// The text the menu bar shows, for the chosen style.
    var effectiveMenuBarLabel: MenuBarLabel { menuBarIconStyle.shownLabel(menuBarLabel) }

    /// Whether an app never gets a slice.
    func isExcluded(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        return excludedApps.contains(bundleIdentifier)
    }

    func exclude(bundleIdentifier: String) {
        guard !excludedApps.contains(bundleIdentifier) else { return }
        excludedApps.append(bundleIdentifier)
    }

    // MARK: - Keys

    private enum Key {
        static let menuBarIconStyle = "menuBarIconStyle"
        static let menuBarLabel = "menuBarLabel"
        static let showsPercentageInside = "showsPercentageInside"
        static let legacyPercentageStyle = "percentageStyle"
        static let usesColor = "usesColor"
        static let panelOrder = "panelOrder"
        static let panelHidden = "panelHidden"
        static let centerLabel = "centerLabel"
        static let maximumApps = "maximumApps"
        static let confirmsQuit = "confirmsQuit"
        static let showsChargingAnimation = "showsChargingAnimation"
        static let chargingMotion = "chargingMotion"
        static let trickleMotion = "trickleMotion"
        static let holdingMotion = "holdingMotion"
        static let excludedApps = "excludedApps"
        static let notifiesWhenLow = "notifiesWhenLow"
        static let lowBatteryLevels = "lowBatteryLevels"
        static let featuresOff = "featuresOff"
        static let legacyRecordsHistory = "recordsHistory"
        static let showsHistory = "showsHistory"
        static let notifiesAboutRunawayApps = "notifiesAboutRunawayApps"
        static let historyRange = "historyRange"
        static let notifiesAboutUnusualDrain = "notifiesAboutUnusualDrain"
        static let notifiesAboutNewApps = "notifiesAboutNewApps"
        static let showsAccessoryCard = "showsAccessoryCard"
        static let accessoryCardPosition = "accessoryCardPosition"
        static let accessoryCardDuration = "accessoryCardDuration"
        static let notifiesWhenAccessoryLow = "notifiesWhenAccessoryLow"
        static let accessoryLowBatteryLevel = "accessoryLowBatteryLevel"
        static let showsReplaceTip = "showsReplaceTip"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let showsWhatsNew = "showsWhatsNew"
        static let whatsNewSeenVersion = "whatsNewSeenVersion"
        static let panelShortcut = "panelShortcut"
        static let showsSystemSlice = "showsSystemSlice"
        static let chargeLimitAfterTopUp = "chargeLimitAfterTopUp"
        static let notifiesWhenCharged = "notifiesWhenCharged"
        static let chargedLevel = "chargedLevel"
        static let playsChargingChime = "playsChargingChime"
        static let chimeMoments = "chimeMoments"
        static let chimeSound = "chimeSound"
        static let notifiesAboutSleepDrain = "notifiesAboutSleepDrain"
        static let notifiesWhenKeptAwake = "notifiesWhenKeptAwake"
        static let keptAwakeHours = "keptAwakeHours"
        static let historyRetention = "historyRetention"
        static let historyPeriod = "historyPeriod"
        static let showsDevices = "showsDevices"
        static let showsForecast = "showsForecast"
        static let usesOwnTimeEstimates = "usesOwnTimeEstimates"
        static let notifiesWeeklySummary = "notifiesWeeklySummary"
        static let weeklySummarySentFor = "weeklySummarySentFor"
        static let notifiesAboutCellBalance = "notifiesAboutCellBalance"
        static let cellBalanceNotifiedAt = "cellBalanceNotifiedAt"
        static let rules = "rules"
    }
}
