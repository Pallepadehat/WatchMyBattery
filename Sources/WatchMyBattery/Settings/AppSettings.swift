import BatteryKit
import Foundation
import Observation

/// How the battery looks in the menu bar.
enum MenuBarIconStyle: String, CaseIterable, Identifiable {
    /// A battery, like macOS's own.
    case battery
    /// A ring that fills as it charges.
    case ring
    /// No icon: only the text beside it.
    case textOnly

    var id: Self { self }

    /// The text shown with this style: text only always has some, the percentage unless something else was chosen.
    func shownLabel(_ chosen: MenuBarLabel) -> MenuBarLabel {
        self == .textOnly && chosen == .none ? .percentage : chosen
    }

    var title: LocalizedStringResource {
        switch self {
        case .battery: "Battery"
        case .ring: "Ring"
        case .textOnly: "Text Only"
        }
    }
}

extension MenuBarLabel {
    var title: LocalizedStringResource {
        switch self {
        case .none: "Nothing"
        case .percentage: "Percentage"
        case .timeRemaining: "Time Left"
        case .powerDraw: "Power Draw"
        }
    }
}

/// A style of one of the menu bar's motions, as Settings lists it.
protocol MotionStyle: Hashable, Identifiable, CaseIterable where AllCases: RandomAccessCollection {
    var title: LocalizedStringResource { get }
}

extension ChargingMotionStyle: MotionStyle {
    var title: LocalizedStringResource {
        switch self {
        case .flow: "Flow"
        case .liquid: "Liquid"
        case .stripes: "Stripes"
        }
    }
}

extension TrickleMotionStyle: MotionStyle {
    var title: LocalizedStringResource {
        switch self {
        case .calmLiquid: "Calm Liquid"
        case .slowPulse: "Slow Pulse"
        }
    }
}

extension HoldingMotionStyle: MotionStyle {
    var title: LocalizedStringResource {
        switch self {
        case .stillWater: "Still Water"
        case .heartbeat: "Heartbeat"
        case .breathing: "Breathing"
        }
    }
}

/// When the charging chime plays.
enum ChimeMoments: String, CaseIterable, Identifiable {
    case pluggingInAndUnplugging
    /// Most MacBooks already chime when you plug in.
    case unpluggingOnly

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .pluggingInAndUnplugging: "Plugging In and Unplugging"
        case .unpluggingOnly: "Unplugging Only"
        }
    }

    func includes(_ change: PowerChange) -> Bool {
        self == .pluggingInAndUnplugging || change == .unplugged
    }
}

/// The sound the charging chime makes.
enum ChimeSound: String, CaseIterable, Identifiable {
    /// WatchMyBattery's own: two notes, rising as you plug in and falling as you unplug (see ``ChimeSynth``).
    case watchMyBattery
    case glass = "Glass"
    case pop = "Pop"
    case purr = "Purr"
    case tink = "Tink"
    case bottle = "Bottle"

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .watchMyBattery: "WatchMyBattery"
        case .glass: "Glass"
        case .pop: "Pop"
        case .purr: "Purr"
        case .tink: "Tink"
        case .bottle: "Bottle"
        }
    }
}

/// What the middle of the panel's big battery shows.
enum CenterLabel: String, CaseIterable, Identifiable {
    case timeRemaining
    case percentage

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .timeRemaining: "Time remaining"
        case .percentage: "Percentage"
        }
    }
}

/// Where the AirPods card slides in.
enum AccessoryCardPosition: String, CaseIterable, Identifiable {
    /// Under the battery in the menu bar, where the panel opens.
    case belowIcon
    case topCenter
    /// In the corner, where notifications appear.
    case topRight

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .belowIcon: "Below the Menu Bar Icon"
        case .topCenter: "Top Center"
        case .topRight: "Top Right"
        }
    }
}

/// How far back the panel's history looks.
enum HistoryRange: String, CaseIterable, Identifiable {
    case day
    case tenDays

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .day: "24 Hours"
        case .tenDays: "10 Days"
        }
    }
}

/// How long the hourly history is kept.
enum HistoryRetention: Int, CaseIterable, Identifiable {
    case twoWeeks = 14
    case month = 30
    case threeMonths = 90
    case year = 365

    var id: Self { self }
    var interval: TimeInterval { TimeInterval(rawValue) * 24 * 3600 }

    var title: LocalizedStringResource {
        switch self {
        case .twoWeeks: "2 Weeks"
        case .month: "1 Month"
        case .threeMonths: "3 Months"
        case .year: "1 Year"
        }
    }
}

/// How far back Settings › Stats › Usage looks. Never further than the history is kept (see ``HistoryRetention``).
enum HistoryPeriod: Int, CaseIterable, Identifiable {
    case week = 7
    case twoWeeks = 14
    case month = 30
    case threeMonths = 90
    case year = 365

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .week: "7 Days"
        case .twoWeeks: "14 Days"
        case .month: "30 Days"
        case .threeMonths: "3 Months"
        case .year: "1 Year"
        }
    }

    /// "than the month before": what an app's trend is compared with.
    var before: LocalizedStringResource {
        switch self {
        case .week: "than the week before"
        case .twoWeeks: "than the 2 weeks before"
        case .month: "than the month before"
        case .threeMonths: "than the 3 months before"
        case .year: "than the year before"
        }
    }

    /// A bar a day, or a bar a week over a year, so the bars stay wide enough to read.
    var granularity: UsageReport.Granularity { self == .year ? .week : .day }

    /// The first day in it, ending with today.
    func start(endingAt now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(rawValue - 1), to: today) ?? today
    }

    /// The periods there's history for, kept as long as `retention`.
    static func available(keeping retention: HistoryRetention) -> [HistoryPeriod] {
        allCases.filter { $0.rawValue <= retention.rawValue }
    }

    /// This one, or the longest there's history for.
    func limited(to retention: HistoryRetention) -> HistoryPeriod {
        rawValue <= retention.rawValue ? self : Self.available(keeping: retention).last ?? .week
    }
}

/// The user's preferences, saved in `UserDefaults` as they change.
@Observable
final class AppSettings {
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

    /// Bundle identifiers of apps that never get a slice, so they can't be dragged out by accident.
    var excludedApps: [String] {
        didSet { defaults.set(excludedApps, forKey: Key.excludedApps) }
    }

    /// Send a notification when the battery runs low.
    var notifiesWhenLow: Bool {
        didSet { defaults.set(notifiesWhenLow, forKey: Key.notifiesWhenLow) }
    }

    /// The percentages a low battery notification is sent at, highest first.
    var lowBatteryLevels: [Int] {
        didSet { defaults.set(lowBatteryLevels, forKey: Key.lowBatteryLevels) }
    }

    /// Keep a history of the battery level and the apps using it (measured every few minutes on battery).
    var recordsHistory: Bool {
        didSet { defaults.set(recordsHistory, forKey: Key.recordsHistory) }
    }

    /// The panel's history section is open.
    var showsHistory: Bool {
        didSet { defaults.set(showsHistory, forKey: Key.showsHistory) }
    }

    /// Send a notification when an app uses a lot of power for a while.
    var notifiesAboutRunawayApps: Bool {
        didSet { defaults.set(notifiesAboutRunawayApps, forKey: Key.notifiesAboutRunawayApps) }
    }

    /// The panel's history shows the last day, or the last ten.
    var historyRange: HistoryRange {
        didSet { defaults.set(historyRange.rawValue, forKey: Key.historyRange) }
    }

    /// Insights ("More than usual", a new app, a meeting) show in the panel.
    var showsInsights: Bool {
        didSet { defaults.set(showsInsights, forKey: Key.showsInsights) }
    }

    /// Warn when the battery won't last through the next meeting on the calendar.
    var warnsBeforeMeetings: Bool {
        didSet { defaults.set(warnsBeforeMeetings, forKey: Key.warnsBeforeMeetings) }
    }

    /// How many minutes before a meeting to warn, one of ``MeetingCheck/leadChoices``.
    var meetingWarningLead: Int {
        didSet { defaults.set(meetingWarningLead, forKey: Key.meetingWarningLead) }
    }

    /// Send a notification when the Mac uses clearly more power than usual for the time of day.
    var notifiesAboutUnusualDrain: Bool {
        didSet { defaults.set(notifiesAboutUnusualDrain, forKey: Key.notifiesAboutUnusualDrain) }
    }

    /// Send a notification when a new app is among the hungriest.
    var notifiesAboutNewApps: Bool {
        didSet { defaults.set(notifiesAboutNewApps, forKey: Key.notifiesAboutNewApps) }
    }

    /// The panel lists connected accessories with a battery.
    var showsAccessories: Bool {
        didSet { defaults.set(showsAccessories, forKey: Key.showsAccessories) }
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

    /// Send a notification when an accessory's battery runs low.
    var notifiesWhenAccessoryLow: Bool {
        didSet { defaults.set(notifiesWhenAccessoryLow, forKey: Key.notifiesWhenAccessoryLow) }
    }

    /// The percentage an accessory notification is sent at.
    var accessoryLowBatteryLevel: Int {
        didSet { defaults.set(accessoryLowBatteryLevel, forKey: Key.accessoryLowBatteryLevel) }
    }

    /// The panel gives display, graphics and macOS itself a slice of their own: the power no app accounts for.
    var showsSystemSlice: Bool {
        didSet { defaults.set(showsSystemSlice, forKey: Key.showsSystemSlice) }
    }

    /// The panel shows the battery's temperature, voltage and current.
    var showsBatteryReadings: Bool {
        didSet { defaults.set(showsBatteryReadings, forKey: Key.showsBatteryReadings) }
    }

    /// The panel has the charge limit's control.
    var showsChargeLimit: Bool {
        didSet { defaults.set(showsChargeLimit, forKey: Key.showsChargeLimit) }
    }

    /// The limit to go back to once a one-off charge to 100% is done; 0 for none.
    var chargeLimitAfterTopUp: Int {
        didSet { defaults.set(chargeLimitAfterTopUp, forKey: Key.chargeLimitAfterTopUp) }
    }

    /// Send a notification when the battery has charged to ``chargedLevel``, to unplug it by hand.
    var notifiesWhenCharged: Bool {
        didSet { defaults.set(notifiesWhenCharged, forKey: Key.notifiesWhenCharged) }
    }

    var chargedLevel: Int {
        didSet { defaults.set(chargedLevel, forKey: Key.chargedLevel) }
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

    /// The panel shows the last sleep and what's keeping the Mac awake.
    var showsSleep: Bool {
        didSet { defaults.set(showsSleep, forKey: Key.showsSleep) }
    }

    /// Send a notification after waking when the Mac used clearly too much battery asleep.
    var notifiesAboutSleepDrain: Bool {
        didSet { defaults.set(notifiesAboutSleepDrain, forKey: Key.notifiesAboutSleepDrain) }
    }

    var historyRetention: HistoryRetention {
        didSet { defaults.set(historyRetention.rawValue, forKey: Key.historyRetention) }
    }

    /// How far back Settings › Stats › Usage looks.
    var historyPeriod: HistoryPeriod {
        didSet { defaults.set(historyPeriod.rawValue, forKey: Key.historyPeriod) }
    }

    /// iPhones and iPads that trust this Mac show with the accessories.
    var showsDevices: Bool {
        didSet { defaults.set(showsDevices, forKey: Key.showsDevices) }
    }

    /// The tip about hiding the built-in battery icon, until it's dismissed.
    var showsReplaceTip: Bool {
        didSet { defaults.set(showsReplaceTip, forKey: Key.showsReplaceTip) }
    }

    /// The welcome tour has been through (or closed). It's shown once, to everyone, from 0.4.0 on: updating from 0.3
    /// too, as the menu bar's settings changed.
    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }

    /// Count this Mac among the ones running WatchMyBattery: a ping a day with a random ID and the versions, nothing else
    /// (see ``UsageStats``). Off until it's turned on, in the welcome tour or Settings › General.
    var sharesUsageStats: Bool {
        didSet { defaults.set(sharesUsageStats, forKey: Key.sharesUsageStats) }
    }

    /// The random ID the pings are sent with, made when sharing is turned on and forgotten when it's turned off.
    var usageStatsID: String? {
        didSet { defaults.set(usageStatsID, forKey: Key.usageStatsID) }
    }

    /// When the last ping got through, so there's at most one a day.
    var usageStatsSentAt: Date? {
        didSet { defaults.set(usageStatsSentAt, forKey: Key.usageStatsSentAt) }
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

    /// A notification on Monday morning summing up the week before.
    var notifiesWeeklySummary: Bool {
        didSet { defaults.set(notifiesWeeklySummary, forKey: Key.notifiesWeeklySummary) }
    }

    /// The start of the last week the summary went out for, so it goes out once a week.
    var weeklySummarySentFor: Date? {
        didSet { defaults.set(weeklySummarySentFor, forKey: Key.weeklySummarySentFor) }
    }

    /// What to do by itself when the battery or the charger changes (Settings › Rules).
    var rules: [BatteryRule] {
        didSet { defaults.set(BatteryRule.encode(rules), forKey: Key.rules) }
    }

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

    static let appCountRange = 1...4
    /// Levels a low battery notification can be sent at.
    static let lowBatteryChoices = [5, 10, 15, 20, 25, 30]
    /// Levels an accessory notification can be sent at.
    static let accessoryLowBatteryChoices = [10, 15, 20, 25, 30]
    /// Levels the "charged" notification can be sent at.
    static let chargedLevelChoices = [80, 85, 90, 95, 100]
    /// How long the AirPods card can stay, in seconds.
    static let accessoryCardDurations = [3, 5, 8, 12]

    @ObservationIgnored private let defaults: UserDefaults

    /// The settings the app runs with: the user's, or fresh ones of its own in an isolated run (see ``LaunchOptions``).
    static func forLaunch() -> AppSettings {
        guard LaunchOptions.isIsolated, let defaults = UserDefaults(suiteName: LaunchOptions.isolatedDefaultsDomain) else {
            return AppSettings()
        }
        defaults.removePersistentDomain(forName: LaunchOptions.isolatedDefaultsDomain)
        let settings = AppSettings(defaults: defaults)
        // The welcome tour would open on every isolated run; `--show-onboarding` opens it when it's wanted.
        settings.hasCompletedOnboarding = true
        return settings
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.menuBarIconStyle: MenuBarIconStyle.battery.rawValue,
            Key.usesColor: true,
            Key.centerLabel: CenterLabel.timeRemaining.rawValue,
            Key.maximumApps: 4,
            Key.confirmsQuit: false,
            Key.showsChargingAnimation: true,
            Key.chargingMotion: ChargingMotionStyle.flow.rawValue,
            Key.trickleMotion: TrickleMotionStyle.slowPulse.rawValue,
            Key.holdingMotion: HoldingMotionStyle.breathing.rawValue,
            Key.excludedApps: [String](),
            Key.notifiesWhenLow: false,
            Key.lowBatteryLevels: [20, 10],
            Key.recordsHistory: true,
            Key.showsHistory: true,
            Key.notifiesAboutRunawayApps: false,
            Key.historyRange: HistoryRange.day.rawValue,
            Key.showsInsights: true,
            Key.warnsBeforeMeetings: false,
            Key.meetingWarningLead: MeetingCheck.defaultLead,
            Key.notifiesAboutUnusualDrain: false,
            Key.notifiesAboutNewApps: false,
            Key.showsAccessories: true,
            Key.showsAccessoryCard: true,
            Key.accessoryCardPosition: AccessoryCardPosition.belowIcon.rawValue,
            Key.accessoryCardDuration: 5,
            Key.notifiesWhenAccessoryLow: false,
            Key.accessoryLowBatteryLevel: 20,
            Key.showsReplaceTip: true,
            Key.hasCompletedOnboarding: false,
            Key.showsSystemSlice: true,
            Key.showsBatteryReadings: true,
            Key.showsChargeLimit: true,
            Key.chargeLimitAfterTopUp: 0,
            Key.notifiesWhenCharged: false,
            Key.chargedLevel: 80,
            Key.playsChargingChime: false,
            Key.chimeMoments: ChimeMoments.pluggingInAndUnplugging.rawValue,
            Key.chimeSound: ChimeSound.watchMyBattery.rawValue,
            Key.showsSleep: true,
            Key.notifiesAboutSleepDrain: false,
            Key.historyRetention: HistoryRetention.twoWeeks.rawValue,
            Key.historyPeriod: HistoryPeriod.twoWeeks.rawValue,
            Key.showsDevices: true,
            Key.sharesUsageStats: false,
            Key.showsForecast: true,
            Key.usesOwnTimeEstimates: true,
            Key.notifiesWeeklySummary: false,
        ])
        menuBarIconStyle = MenuBarIconStyle(rawValue: defaults.string(forKey: Key.menuBarIconStyle) ?? "") ?? .battery
        // Up to 0.3.3, one "percentage style" said whether the percentage was hidden, inside the battery or beside it.
        let legacyStyle = defaults.string(forKey: Key.legacyPercentageStyle)
        menuBarLabel = MenuBarLabel(rawValue: defaults.string(forKey: Key.menuBarLabel) ?? "") ?? (legacyStyle == "beside" ? .percentage : .none)
        showsPercentageInside = defaults.object(forKey: Key.showsPercentageInside) as? Bool ?? (legacyStyle == "inside")
        usesColor = defaults.bool(forKey: Key.usesColor)
        centerLabel = CenterLabel(rawValue: defaults.string(forKey: Key.centerLabel) ?? "") ?? .timeRemaining
        maximumApps = min(max(defaults.integer(forKey: Key.maximumApps), Self.appCountRange.lowerBound), Self.appCountRange.upperBound)
        confirmsQuit = defaults.bool(forKey: Key.confirmsQuit)
        showsChargingAnimation = defaults.bool(forKey: Key.showsChargingAnimation)
        chargingMotion = ChargingMotionStyle(rawValue: defaults.string(forKey: Key.chargingMotion) ?? "") ?? .flow
        trickleMotion = TrickleMotionStyle(rawValue: defaults.string(forKey: Key.trickleMotion) ?? "") ?? .slowPulse
        holdingMotion = HoldingMotionStyle(rawValue: defaults.string(forKey: Key.holdingMotion) ?? "") ?? .breathing
        excludedApps = defaults.stringArray(forKey: Key.excludedApps) ?? []
        notifiesWhenLow = defaults.bool(forKey: Key.notifiesWhenLow)
        lowBatteryLevels = ((defaults.array(forKey: Key.lowBatteryLevels) as? [Int]) ?? [20, 10])
            .filter(Self.lowBatteryChoices.contains).sorted(by: >)
        recordsHistory = defaults.bool(forKey: Key.recordsHistory)
        showsHistory = defaults.bool(forKey: Key.showsHistory)
        notifiesAboutRunawayApps = defaults.bool(forKey: Key.notifiesAboutRunawayApps)
        historyRange = HistoryRange(rawValue: defaults.string(forKey: Key.historyRange) ?? "") ?? .day
        showsInsights = defaults.bool(forKey: Key.showsInsights)
        warnsBeforeMeetings = defaults.bool(forKey: Key.warnsBeforeMeetings)
        let lead = defaults.integer(forKey: Key.meetingWarningLead)
        meetingWarningLead = MeetingCheck.leadChoices.contains(lead) ? lead : MeetingCheck.defaultLead
        notifiesAboutUnusualDrain = defaults.bool(forKey: Key.notifiesAboutUnusualDrain)
        notifiesAboutNewApps = defaults.bool(forKey: Key.notifiesAboutNewApps)
        showsAccessories = defaults.bool(forKey: Key.showsAccessories)
        showsAccessoryCard = defaults.bool(forKey: Key.showsAccessoryCard)
        accessoryCardPosition = AccessoryCardPosition(rawValue: defaults.string(forKey: Key.accessoryCardPosition) ?? "") ?? .belowIcon
        let duration = defaults.integer(forKey: Key.accessoryCardDuration)
        accessoryCardDuration = Self.accessoryCardDurations.contains(duration) ? duration : 5
        notifiesWhenAccessoryLow = defaults.bool(forKey: Key.notifiesWhenAccessoryLow)
        let accessoryLevel = defaults.integer(forKey: Key.accessoryLowBatteryLevel)
        accessoryLowBatteryLevel = Self.accessoryLowBatteryChoices.contains(accessoryLevel) ? accessoryLevel : 20
        showsSystemSlice = defaults.bool(forKey: Key.showsSystemSlice)
        showsBatteryReadings = defaults.bool(forKey: Key.showsBatteryReadings)
        showsChargeLimit = defaults.bool(forKey: Key.showsChargeLimit)
        chargeLimitAfterTopUp = defaults.integer(forKey: Key.chargeLimitAfterTopUp)
        notifiesWhenCharged = defaults.bool(forKey: Key.notifiesWhenCharged)
        let charged = defaults.integer(forKey: Key.chargedLevel)
        chargedLevel = Self.chargedLevelChoices.contains(charged) ? charged : 80
        playsChargingChime = defaults.bool(forKey: Key.playsChargingChime)
        chimeMoments = ChimeMoments(rawValue: defaults.string(forKey: Key.chimeMoments) ?? "") ?? .pluggingInAndUnplugging
        chimeSound = ChimeSound(rawValue: defaults.string(forKey: Key.chimeSound) ?? "") ?? .watchMyBattery
        showsSleep = defaults.bool(forKey: Key.showsSleep)
        notifiesAboutSleepDrain = defaults.bool(forKey: Key.notifiesAboutSleepDrain)
        historyRetention = HistoryRetention(rawValue: defaults.integer(forKey: Key.historyRetention)) ?? .twoWeeks
        historyPeriod = HistoryPeriod(rawValue: defaults.integer(forKey: Key.historyPeriod)) ?? .twoWeeks
        showsDevices = defaults.bool(forKey: Key.showsDevices)
        showsReplaceTip = defaults.bool(forKey: Key.showsReplaceTip)
        hasCompletedOnboarding = defaults.bool(forKey: Key.hasCompletedOnboarding)
        sharesUsageStats = defaults.bool(forKey: Key.sharesUsageStats)
        usageStatsID = defaults.string(forKey: Key.usageStatsID)
        usageStatsSentAt = defaults.object(forKey: Key.usageStatsSentAt) as? Date
        panelShortcut = defaults.data(forKey: Key.panelShortcut).flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) }
        showsForecast = defaults.bool(forKey: Key.showsForecast)
        usesOwnTimeEstimates = defaults.bool(forKey: Key.usesOwnTimeEstimates)
        notifiesWeeklySummary = defaults.bool(forKey: Key.notifiesWeeklySummary)
        weeklySummarySentFor = defaults.object(forKey: Key.weeklySummarySentFor) as? Date
        rules = BatteryRule.decode(defaults.data(forKey: Key.rules))

        if legacyStyle != nil {
            defaults.set(menuBarLabel.rawValue, forKey: Key.menuBarLabel)
            defaults.set(showsPercentageInside, forKey: Key.showsPercentageInside)
            defaults.removeObject(forKey: Key.legacyPercentageStyle)
        }
    }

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

    private enum Key {
        static let menuBarIconStyle = "menuBarIconStyle"
        static let menuBarLabel = "menuBarLabel"
        static let showsPercentageInside = "showsPercentageInside"
        static let legacyPercentageStyle = "percentageStyle"
        static let usesColor = "usesColor"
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
        static let recordsHistory = "recordsHistory"
        static let showsHistory = "showsHistory"
        static let notifiesAboutRunawayApps = "notifiesAboutRunawayApps"
        static let historyRange = "historyRange"
        static let showsInsights = "showsInsights"
        static let warnsBeforeMeetings = "warnsBeforeMeetings"
        static let meetingWarningLead = "meetingWarningLead"
        static let notifiesAboutUnusualDrain = "notifiesAboutUnusualDrain"
        static let notifiesAboutNewApps = "notifiesAboutNewApps"
        static let showsAccessories = "showsAccessories"
        static let showsAccessoryCard = "showsAccessoryCard"
        static let accessoryCardPosition = "accessoryCardPosition"
        static let accessoryCardDuration = "accessoryCardDuration"
        static let notifiesWhenAccessoryLow = "notifiesWhenAccessoryLow"
        static let accessoryLowBatteryLevel = "accessoryLowBatteryLevel"
        static let showsReplaceTip = "showsReplaceTip"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let panelShortcut = "panelShortcut"
        static let showsSystemSlice = "showsSystemSlice"
        static let showsBatteryReadings = "showsBatteryReadings"
        static let showsChargeLimit = "showsChargeLimit"
        static let chargeLimitAfterTopUp = "chargeLimitAfterTopUp"
        static let notifiesWhenCharged = "notifiesWhenCharged"
        static let chargedLevel = "chargedLevel"
        static let playsChargingChime = "playsChargingChime"
        static let chimeMoments = "chimeMoments"
        static let chimeSound = "chimeSound"
        static let showsSleep = "showsSleep"
        static let notifiesAboutSleepDrain = "notifiesAboutSleepDrain"
        static let historyRetention = "historyRetention"
        static let historyPeriod = "historyPeriod"
        static let showsDevices = "showsDevices"
        static let sharesUsageStats = "sharesUsageStats"
        static let usageStatsID = "usageStatsID"
        static let usageStatsSentAt = "usageStatsSentAt"
        static let showsForecast = "showsForecast"
        static let usesOwnTimeEstimates = "usesOwnTimeEstimates"
        static let notifiesWeeklySummary = "notifiesWeeklySummary"
        static let weeklySummarySentFor = "weeklySummarySentFor"
        static let rules = "rules"
    }
}
