import BatteryKit
import SwiftUI

// The one-line rows under the history's charts: a figure or two, named on the left.

/// "Tuesday 12 Nov  2:10 on battery · 34% used", for the day picked in the chart, with a way back to all ten.
struct SelectedDayRow: View {
    let day: UsageProfile.Day
    let clear: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(day.start, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(details)
                .monospacedDigit()
                .lineLimit(1)
            DismissButton(title: String(localized: "the day"), action: clear)
                .help("Back to the last 10 days")
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        String(localized: "\(TimeFormat.clock(day.batterySeconds)) on battery · \(HistoryText.points(Double(day.drained))) used")
    }
}

/// An average day on battery, over the days that had any.
struct AverageDay {
    let batteryTime: TimeInterval
    /// Percentage points.
    let used: Double

    init?(_ days: [UsageProfile.Day]) {
        let used = days.filter { $0.drained > 0 || $0.batterySeconds >= 60 }
        guard !used.isEmpty else { return nil }
        batteryTime = used.reduce(0) { $0 + $1.batterySeconds } / Double(used.count)
        self.used = Double(used.reduce(0) { $0 + $1.drained }) / Double(used.count)
    }
}

/// "Average day  2:10 on battery · 34% used".
struct AverageDayRow: View {
    let average: AverageDay

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Average day")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(details)
                .monospacedDigit()
        }
        .font(.system(size: 12))
        .help(Text("Over the days the Mac ran on battery. Time on battery includes time asleep."))
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        let used = (average.used / 100).formatted(.percent.precision(.fractionLength(0)))
        return String(localized: "\(TimeFormat.clock(average.batteryTime)) on battery · \(used) used")
    }
}

/// "On battery  2:14 · 8% an hour": time since it was last unplugged, and the average drain.
struct SinceUnpluggedRow: View {
    let stretch: BatteryHistory.BatteryStretch

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("On battery")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(details)
                .monospacedDigit()
        }
        .font(.system(size: 12))
        .help(Text("Since \(stretch.since.formatted(date: .omitted, time: .shortened)), when the Mac was unplugged. The average includes time asleep."))
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        var parts = [TimeFormat.clock(stretch.duration)]
        if let perHour = stretch.perHour {
            // Whole percents: the battery only reports whole percents, so anything finer would be made up.
            let rate = (max(perHour, 1) / 100).formatted(.percent.precision(.fractionLength(0)))
            parts.append(String(localized: "\(rate) an hour"))
        }
        return parts.joined(separator: " · ")
    }
}

/// "Forecast · 20% around 16:40": when the battery should run low, at the pace it's going and how it usually goes later
/// in the day, as the chart's dashed line shows.
struct ForecastRow: View {
    let forecast: BatteryForecast

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Forecast")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            // Both times when they fit on the line; otherwise the first, the one that matters sooner.
            ViewThatFits(in: .horizontal) {
                Text(details(includingEmpty: true))
                Text(details(includingEmpty: false))
            }
            .monospacedDigit()
            .lineLimit(1)
        }
        .font(.system(size: 12))
        .help(help)
        .accessibilityElement(children: .combine)
    }

    private func details(includingEmpty: Bool) -> String {
        let low = (Double(forecast.lowLevel) / 100).formatted(.percent.precision(.fractionLength(0)))
        var parts: [String] = []
        if let reachesLow = forecast.reachesLow {
            parts.append(String(localized: "\(low) around \(Self.time(reachesLow))"))
        }
        if let runsOut = forecast.runsOut, includingEmpty || parts.isEmpty {
            parts.append(String(localized: "empty around \(Self.time(runsOut))"))
        }
        return parts.joined(separator: " · ")
    }

    /// "16:40", or "Tue 08:10" when it's not today.
    private static func time(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    private var help: Text {
        let basis =
            switch forecast.basis {
            case .usualDay:
                Text(
                    "At the pace your Mac is going now, then the way the battery usually goes at these hours, on weekdays or weekends as today is. A guess, not a promise: it moves with what you do."
                )
            case .currentPace:
                Text("At the pace your Mac is going now. Once there's a few days of history, it also counts how the battery usually goes later in the day.")
            }
        guard let session = forecast.session else { return basis }
        return Text("\(basis) \(Text("With \(session.app.name) open, it also counts how fast the battery usually goes while it runs."))")
    }
}
