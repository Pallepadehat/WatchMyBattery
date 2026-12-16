import AppKit
import BatteryKit
import Foundation

/// How rules read, in Settings and their notifications.
enum RuleText {
    /// "When the battery drops to 20%".
    static func trigger(_ trigger: BatteryRule.Trigger) -> String {
        switch trigger {
        case .dropsTo(let level): String(localized: "When the battery drops to \(PercentFormat.level(level))")
        case .chargesTo(let level): String(localized: "When the battery charges to \(PercentFormat.level(level))")
        case .pluggedIn: String(localized: "When the charger is connected")
        case .unplugged: String(localized: "When the charger is disconnected")
        }
    }

    /// The kind of trigger, without its level, for the picker.
    static func triggerKind(_ trigger: BatteryRule.Trigger) -> String {
        switch trigger {
        case .dropsTo: String(localized: "Battery drops to")
        case .chargesTo: String(localized: "Battery charges to")
        case .pluggedIn: String(localized: "Charger connected")
        case .unplugged: String(localized: "Charger disconnected")
        }
    }

    static func triggerSymbol(_ trigger: BatteryRule.Trigger) -> String {
        switch trigger {
        case .dropsTo: "battery.25percent"
        case .chargesTo: "battery.100percent.bolt"
        case .pluggedIn: "powerplug.fill"
        case .unplugged: "powerplug.portrait"
        }
    }

    /// "Turn on Low Power Mode", "Quit Docker and Figma".
    static func action(_ action: BatteryRule.Action) -> String {
        switch action {
        case .lowPowerMode(true): String(localized: "Turn on Low Power Mode")
        case .lowPowerMode(false): String(localized: "Turn off Low Power Mode")
        case .quitApps(let apps) where apps.isEmpty: String(localized: "Quit apps")
        case .quitApps(let apps): String(localized: "Quit \(apps.map(InstalledApp.name(of:)).formatted(.list(type: .and)))")
        case .runShortcut(let name) where name.isEmpty: String(localized: "Run a shortcut")
        case .runShortcut(let name): String(localized: "Run “\(name)”")
        case .notify: String(localized: "Send a notification")
        case .chargeLimit(let level) where level >= 100: String(localized: "Turn off the charge limit")
        case .chargeLimit(let level): String(localized: "Limit charging to \(PercentFormat.level(level))")
        }
    }

    static func actionSymbol(_ action: BatteryRule.Action) -> String {
        switch action {
        case .lowPowerMode: "leaf.fill"
        case .quitApps: "xmark.app.fill"
        case .runShortcut: "square.2.layers.3d.top.filled"
        case .notify: "bell.badge.fill"
        case .chargeLimit: "battery.75percent"
        }
    }

    /// "Battery at 20%", "Charger connected": the notification a rule sends.
    static func notificationTitle(for trigger: BatteryRule.Trigger) -> String {
        switch trigger {
        case .dropsTo(let level), .chargesTo(let level): String(localized: "Battery at \(PercentFormat.level(level))")
        case .pluggedIn: String(localized: "Charger connected")
        case .unplugged: String(localized: "Charger disconnected")
        }
    }
}

/// How the weekly summary reads, in its notification and Settings › History.
enum WeeklySummaryText {
    /// "Last week: 14 hours on battery".
    static func notificationTitle(_ summary: WeeklySummary) -> String {
        String(localized: "Last week: \(DurationText.spoken(summary.totals.batterySeconds)) on battery")
    }

    /// "Used 150% of the battery, 20% more than the week before. Figma used the most."
    static func notificationBody(_ summary: WeeklySummary) -> String {
        var sentences: [String] = [used(summary)]
        if let top = summary.topApps.first {
            sentences.append(String(localized: "\(top.app.name) used the most."))
        }
        if let grew = summary.biggestRise, grew.app != summary.topApps.first?.app {
            sentences.append(rise(grew))
        }
        return sentences.joined(separator: " ")
    }

    /// "Used 150% of the battery, 20% more than the week before."
    static func used(_ summary: WeeklySummary) -> String {
        let used = PercentFormat.level(summary.totals.drained)
        guard let change = summary.drainedChange, abs(change) >= 0.05 else {
            return String(localized: "Used \(used) of the battery.")
        }
        let amount = PercentFormat.share(abs(change))
        return change > 0
            ? String(localized: "Used \(used) of the battery, \(amount) more than the week before.")
            : String(localized: "Used \(used) of the battery, \(amount) less than the week before.")
    }

    /// "Figma used three times as much as the week before", or "Figma is new this week".
    static func rise(_ rise: WeeklySummary.Rise) -> String {
        guard rise.previousJoules > 0 else { return String(localized: "\(rise.app.name) is new, and used a fair share.") }
        if rise.ratio >= 1.95 {
            return String(localized: "\(rise.app.name) used \(Int(rise.ratio.rounded())) times as much as the week before.")
        }
        let more = PercentFormat.share(rise.ratio - 1)
        return String(localized: "\(rise.app.name) used \(more) more than the week before.")
    }
}
