import BatteryKit
import SwiftUI

/// "Time left 4:10–5:20", or "4:50 +1:10" with what quitting the focused app would add; while charging, "Until full
/// 80% in 25m · 1:05".
struct TimeRow: View {
    let snapshot: BatterySnapshot
    /// What the time stands on: the forecast's range, or the charge curve's.
    let estimate: BatteryMonitor.Estimate
    let estimates: Estimates
    let focusedApp: AppUsage?

    /// Only on battery and while charging; when it's full or holding its charge, the header says so instead.
    static func applies(to snapshot: BatterySnapshot) -> Bool {
        snapshot.chargeState == .discharging || snapshot.chargeState == .charging
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
            Spacer(minLength: 8)
            if !isPreviewingQuit, let detail {
                Text(detail)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .transition(.opacity)
            }
            Text(value)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
            if let gained, gained >= 60 {
                Text(TimeFormat.gain(gained))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(.green)
                    .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            }
        }
        .font(.system(size: 12))
        .animation(.snappy(duration: 0.25), value: focusedApp?.id)
        .animation(.snappy(duration: 0.25), value: snapshot)
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(accessibilityValue)
    }

    private var gained: TimeInterval? {
        focusedApp.map { estimates.timeGained(byQuitting: $0.watts) }
    }

    /// Showing what quitting the app under the pointer would give: one figure and the gain, no range.
    private var isPreviewingQuit: Bool { (gained ?? 0) >= 60 }

    private var title: LocalizedStringKey {
        if let focusedApp, isPreviewingQuit { return "Without \(focusedApp.name)" }
        guard snapshot.chargeState == .charging else { return "Time left" }
        return snapshot.hasChargeLimit ? "Until \(PanelFormat.percent(snapshot.chargeTarget))" : "Until full"
    }

    /// The range, while it isn't sure and nothing's being previewed.
    private var range: ClosedRange<TimeInterval>? {
        guard estimate.replacesTime, !isPreviewingQuit, snapshot.chargeState == .discharging else { return nil }
        return estimate.forecast?.timeLeft.range
    }

    private var value: String {
        if let range { return TimeFormat.range(range) }
        return snapshot.timeRemaining.map(TimeFormat.clock) ?? String(localized: "Calculating…")
    }

    /// While charging, on the way to the time: "80% in 25m ·" while charging is still at full speed, or the clock
    /// time it should get there, "at 14:20 ·".
    private var detail: String? {
        guard estimate.replacesTime, snapshot.chargeState == .charging, let charge = estimate.charge else { return nil }
        if let slows = charge.slowsAt {
            return String(localized: "\(PanelFormat.percent(slows.level)) in \(TimeFormat.compact(slows.time)) ·")
        }
        guard charge.toTarget >= 15 * 60 else { return nil }
        return String(localized: "at \(Self.clockTime(after: charge.toTarget)) ·")
    }

    private var help: Text {
        if isPreviewingQuit { return Text("What quitting it would give back, at the pace your Mac is going now.") }
        if snapshot.chargeState == .charging {
            guard estimate.replacesTime, let charge = estimate.charge else { return Text("macOS's own estimate.") }
            return Self.chargingHelp(charge)
        }
        guard estimate.replacesTime, let forecast = estimate.forecast else { return Text("macOS's own estimate, from the last few minutes.") }
        return Self.timeLeftHelp(forecast)
    }

    private static func timeLeftHelp(_ forecast: BatteryForecast) -> Text {
        let time = forecast.timeLeft
        let likely = TimeFormat.clock(time.likely)
        let opening =
            time.range != nil
            ? Text("Most likely about \(likely). Less if you keep going like the last hour or a busy day; more on a quieter one.")
            : Text("About \(likely).")
        let basis =
            forecast.basis == .usualDay
            ? Text("From the pace your Mac is going now, and how the battery usually goes at this time of day.")
            : Text("From the pace your Mac is going now. Once there's a few days of history, it also counts how the battery usually goes at this time of day.")
        guard let session = forecast.session else { return Text("\(opening) \(basis)") }
        let app = Text(
            "With \(session.app.name) open, it also counts how fast the battery usually goes while it runs: your Mac draws about \(PowerFormat.watts(session.macWatts)) then."
        )
        return Text("\(opening) \(basis) \(app)")
    }

    private static func chargingHelp(_ charge: ChargeEstimate) -> Text {
        let there = Text("There around \(clockTime(after: charge.toTarget)).")
        let opening: Text
        if let slows = charge.slowsAt {
            opening = Text(
                "About \(TimeFormat.compact(slows.time)) to \(PanelFormat.percent(slows.level)), where charging slows down, then \(TimeFormat.compact(charge.toTarget - slows.time)) more. \(there)"
            )
        } else {
            opening = there
        }
        let curve =
            charge.isLearned
            ? Text("How charging slows down as it fills is learned from this battery's own charges.")
            : Text("How charging slows down as it fills is a typical battery's until it's learned from a few of this one's charges.")
        let pace =
            charge.basis == .macOS ? Text("Paced by macOS's estimate until a few percent have come in.") : Text("Paced by the last few percent.")
        return Text("\(opening) \(curve) \(pace)")
    }

    private var accessibilityValue: Text {
        if let range {
            return Text("Between \(Self.spoken(range.lowerBound)) and \(Self.spoken(range.upperBound))")
        }
        guard let time = snapshot.timeRemaining else { return Text("Calculating") }
        if let gained, isPreviewingQuit { return Text("\(Self.spoken(time)), \(Self.spoken(gained)) more") }
        if let slows = estimate.charge?.slowsAt, snapshot.chargeState == .charging, estimate.replacesTime {
            return Text("\(Self.spoken(time)). \(PanelFormat.percent(slows.level)) in \(Self.spoken(slows.time))")
        }
        return Text(Self.spoken(time))
    }

    /// "4 hours, 10 minutes", for VoiceOver.
    private static func spoken(_ seconds: TimeInterval) -> String {
        Duration.seconds((seconds / 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    private static func clockTime(after seconds: TimeInterval) -> String {
        Date().addingTimeInterval(seconds).formatted(date: .omitted, time: .shortened)
    }
}
