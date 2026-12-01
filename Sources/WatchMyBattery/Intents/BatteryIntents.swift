import AppIntents
import BatteryKit
import Foundation

// Actions for Shortcuts and Spotlight. Each reads the battery straight from
// macOS when it runs, so it gives the same answer as the menu bar, whether or
// not the panel has been opened.

/// The battery's charge, as a percentage.
struct GetBatteryLevelIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Battery Level"
    static let description = IntentDescription(
        "Gets the battery's charge, as a percentage from 0 to 100.", categoryName: "Battery")

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let snapshot = PowerSourceReader.read()
        guard snapshot.hasBattery else { throw BatteryIntentError.noBattery }
        let level = snapshot.level.formatted(.percent.precision(.fractionLength(0)))
        let dialog: IntentDialog =
            snapshot.isCharging
            ? "The battery is at \(level) and charging."
            : "The battery is at \(level)."
        return .result(value: snapshot.percentage, dialog: dialog)
    }
}

/// Time until the battery runs out, or until it's full while charging.
struct GetTimeLeftIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Battery Time Left"
    static let description = IntentDescription(
        "Gets how long the battery will last, or how long until it's full while charging. Empty while macOS is still calculating, or when the Mac is plugged in and not charging.",
        categoryName: "Battery")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Measurement<UnitDuration>?> & ProvidesDialog {
        // The running app's time, the panel's, rather than macOS's.
        let snapshot = AppModel.shared?.battery.snapshot ?? PowerSourceReader.read()
        guard snapshot.hasBattery else { throw BatteryIntentError.noBattery }
        let duration = snapshot.timeRemaining.map { Measurement(value: $0 / 60, unit: UnitDuration.minutes) }
        let range = AppModel.shared.flatMap { $0.battery.estimate.replacesTime ? $0.forecast?.timeLeft.range : nil }
        let dialog: IntentDialog
        switch (snapshot.chargeState, snapshot.timeRemaining) {
        case (.discharging, let time?):
            if let range {
                let (low, high, likely) = (TimeFormat.clock(range.lowerBound), TimeFormat.clock(range.upperBound), TimeFormat.clock(time))
                dialog = "Between \(low) and \(high) left, most likely about \(likely)."
            } else {
                dialog = "About \(TimeFormat.clock(time)) left."
            }
        case (.charging, let time?): dialog = "About \(TimeFormat.clock(time)) until full."
        case (.discharging, nil), (.charging, nil): dialog = "macOS is still calculating the time left."
        case (.charged, _): dialog = "The battery is fully charged."
        case (.notCharging, _): dialog = "The Mac is plugged in, and the battery isn't charging."
        }
        return .result(value: duration, dialog: dialog)
    }
}

/// The app using the most energy right now, measured for a couple of seconds.
struct GetHungriestAppIntent: AppIntent {
    static let title: LocalizedStringResource = "Get App Using the Most Energy"
    static let description = IntentDescription(
        "Measures for a couple of seconds, then gets the name of the app using the most energy. Apps hidden in WatchMyBattery's settings are left out.",
        categoryName: "Battery")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String?> & ProvidesDialog {
        let monitor = AppUsageMonitor()
        monitor.excludedApps = Set(AppSettings().excludedApps)
        guard let app = await monitor.hungriestApp() else {
            return .result(value: nil, dialog: "No app is using much energy right now.")
        }
        let estimates = Estimates(snapshot: PowerSourceReader.read(), systemWatts: SystemPowerReader().currentWatts())
        let gained = estimates.timeGained(byQuitting: app.watts)
        let dialog: IntentDialog =
            gained >= 60
            ? "\(app.name) is using the most energy. Quitting it would give you about \(TimeFormat.compact(gained)) more."
            : "\(app.name) is using the most energy."
        return .result(value: app.name, dialog: dialog)
    }
}

/// When the battery should run low, from the forecast the panel draws.
struct GetForecastIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Battery Forecast"
    static let description = IntentDescription(
        "Gets when the battery should reach 20%, at the pace the Mac is going now and the way the battery usually goes later in the day. Empty while plugged in, or when it won't get that low in the next 12 hours.",
        categoryName: "Battery")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Date?> & ProvidesDialog {
        let snapshot = PowerSourceReader.read()
        guard snapshot.hasBattery else { throw BatteryIntentError.noBattery }
        let forecast =
            AppModel.shared?.forecast
            ?? ForecastModel.forecast(snapshot: snapshot, profile: UsageProfile(), history: BatteryHistory(), lowLevel: BatteryIcon.lowPercentage)
        guard snapshot.chargeState == .discharging else {
            return .result(value: nil, dialog: "The Mac is plugged in.")
        }
        guard let forecast, let low = forecast.reachesLow ?? forecast.runsOut else {
            return .result(value: nil, dialog: "The battery should last at least another 12 hours.")
        }
        let time = low.formatted(date: .omitted, time: .shortened)
        let dialog: IntentDialog =
            forecast.reachesLow != nil ? "The battery should reach 20% around \(time)." : "The battery should run out around \(time)."
        return .result(value: low, dialog: dialog)
    }
}

/// Turns Low Power Mode on or off, as the panel's switch does.
struct SetLowPowerModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Low Power Mode"
    static let description = IntentDescription(
        "Turns Low Power Mode on or off. The first time, macOS asks you to allow WatchMyBattery's helper in System Settings › Login Items.",
        categoryName: "Battery")

    @Parameter(title: "Low Power Mode", default: true)
    var isOn: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Turn Low Power Mode \(\.$isOn)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = AppModel.shared else { throw BatteryIntentError.notRunning }
        guard model.lowPowerMode.isSupported else { throw BatteryIntentError.noLowPowerMode }
        model.setLowPowerMode(isOn)
        return .result(dialog: isOn ? "Turning on Low Power Mode." : "Turning off Low Power Mode.")
    }
}

enum BatteryIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noBattery
    case notRunning
    case noLowPowerMode

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noBattery: "This Mac doesn't have a battery."
        case .notRunning: "WatchMyBattery isn't running."
        case .noLowPowerMode: "This Mac can't switch Low Power Mode."
        }
    }
}

/// Puts the actions in Spotlight and Shortcuts without any setup, with phrases for Siri.
struct WatchMyBatteryShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetBatteryLevelIntent(),
            phrases: [
                "Get the battery level in \(.applicationName)",
                "How much battery is left in \(.applicationName)",
            ],
            shortTitle: "Battery Level",
            systemImageName: "battery.75percent")
        AppShortcut(
            intent: GetTimeLeftIntent(),
            phrases: [
                "Get the battery time left in \(.applicationName)",
                "How long will my battery last in \(.applicationName)",
            ],
            shortTitle: "Time Left",
            systemImageName: "clock")
        AppShortcut(
            intent: GetHungriestAppIntent(),
            phrases: [
                "Which app is using the most energy in \(.applicationName)",
                "Get the hungriest app in \(.applicationName)",
            ],
            shortTitle: "Hungriest App",
            systemImageName: "bolt.fill")
        AppShortcut(
            intent: GetForecastIntent(),
            phrases: [
                "When will my battery run low in \(.applicationName)",
                "Get the battery forecast in \(.applicationName)",
            ],
            shortTitle: "Forecast",
            systemImageName: "chart.line.downtrend.xyaxis")
        AppShortcut(
            intent: SetLowPowerModeIntent(),
            phrases: [
                "Set Low Power Mode in \(.applicationName)"
            ],
            shortTitle: "Low Power Mode",
            systemImageName: "leaf.fill")
    }
}
