import BatteryKit
import SwiftUI

/// The words and numbers the history uses, the same everywhere: in the panel and in Settings › Stats.
enum HistoryText {
    /// "2h 10m", "45m", "412h": time on battery, however long.
    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds >= 60 else { return Duration.seconds(0).formatted(.units(allowed: [.minutes], width: .narrow)) }
        // Past a hundred hours, the minutes are noise.
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds >= 100 * 3600 ? [.hours] : [.hours, .minutes]
        return Duration.seconds((seconds / 60).rounded() * 60).formatted(.units(allowed: units, width: .narrow, maximumUnitCount: 2))
    }

    /// "6%", or "<1%" for a sliver: how much of the battery some energy was, at this Mac's rate
    /// (``BatteryLedger/rate``, the one for the time it's about, so every view of that time agrees); `nil` until
    /// there's a rate.
    static func batteryUse(joules: Double, rate: Double?) -> String? {
        guard let points = BatteryUse.points(joules: joules, rate: rate) else { return nil }
        return batteryPoints(points)
    }

    /// "6%", "171%", or "<1%" for a sliver: percentage points of the battery, however small, and past a whole battery.
    static func batteryPoints(_ points: Double) -> String {
        guard points >= 0.5 else { return "<" + (0.01).formatted(.percent.precision(.fractionLength(0))) }
        return (points / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    /// An app's use for its row: "6% of battery", "171% of battery", or until there's a rate, "18% of apps".
    static func appUse(joules: Double, share: Double, rate: Double?) -> Text {
        appUse(points: BatteryUse.points(joules: joules, rate: rate), share: share)
    }

    /// The same, from percentage points of the battery worked out already (``BatteryLedger``); `nil` for the share.
    static func appUse(points: Double?, share: Double) -> Text {
        if let points {
            return Text("\(Text(batteryPoints(points)).foregroundStyle(.primary).fontWeight(.medium)) of battery")
        }
        return Text("\(Text(Self.share(share)).foregroundStyle(.primary).fontWeight(.medium)) of apps")
    }

    /// "18%", or "<1%" for a sliver.
    static func share(_ fraction: Double) -> String {
        guard fraction >= 0.005 else { return "<" + (0.01).formatted(.percent.precision(.fractionLength(0))) }
        return fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// "34%": percentage points of the battery.
    static func points(_ points: Double) -> String {
        (points / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    /// "14:00" or "2:00 PM", as the Mac shows times.
    static func hourOfDay(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    /// "09" or "9 AM": an hour on a chart's axis, as short as the Mac's clock allows.
    static func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(.dateTime.hour())
    }

    /// "Tuesday 12 Nov", or "Week of 11 Nov": a day or a week of a report, by its start.
    static func periodName(_ start: Date, granularity: UsageReport.Granularity) -> String {
        granularity == .week
            ? String(localized: "Week of \(start.formatted(.dateTime.day().month(.abbreviated)))")
            : start.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    /// "1.2 W", or "<0.1 W".
    static func watts(_ watts: Double) -> String { AppDetailCard.watts(watts) }

    /// "Up 23%", "Down 15%" or "About the same": a change under a tenth either way is noise.
    static func change(_ change: Double) -> String {
        let amount = abs(change).formatted(.percent.precision(.fractionLength(0)))
        if change >= 0.1 { return String(localized: "Up \(amount)") }
        if change <= -0.1 { return String(localized: "Down \(amount)") }
        return String(localized: "About the same")
    }

    /// The panel's one short line about an app: "67% of app use · 2.1 W while running · peaks around 19:00". With
    /// `brief`, two facts at most, for when three don't fit.
    static func peekFacts(_ report: AppUsageReport, brief: Bool = false) -> String {
        var facts = [String(localized: "\(share(report.share)) of app use")]
        if let runningWatts = report.runningWatts {
            facts.append(String(localized: "\(watts(runningWatts)) while running"))
            if brief { return facts.joined(separator: " · ") }
        }
        if let hour = report.busiestHour {
            facts.append(String(localized: "peaks around \(hourOfDay(hour))"))
        } else if report.granularity != .hour, report.dayCount > 1 {
            facts.append(String(localized: "\(report.activeDays) of \(report.dayCount) days"))
        }
        return facts.joined(separator: " · ")
    }
}

extension String {
    /// "18% of what apps used" stays as it is; "on 6 of 10 days" → "On 6 of 10 days", at the start of a line.
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}
