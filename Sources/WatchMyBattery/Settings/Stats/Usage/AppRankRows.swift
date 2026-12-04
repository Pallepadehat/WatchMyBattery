import BatteryKit
import SwiftUI

/// An app's row, like Screen Time's: its icon, its name over a bar for its share, and how much of the battery it used.
struct AppRankRow: View {
    let app: UsageReport.App
    let fraction: Double
    /// Percentage points of the battery per joule; `nil` until it's known.
    let rate: Double?
    let ranking: HistoryPane.AppRanking
    let open: () -> Void

    @State private var isHovered = false

    var body: some View {
        let look = AppLook.of(app.app)
        Button(action: open) {
            HStack(spacing: 10) {
                Image(nsImage: look.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(app.app.name)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        trailing
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    ShareBar(fraction: fraction, tint: look.tint)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isHovered ? .secondary : .tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.app.name)
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens its history.")
    }

    @ViewBuilder private var trailing: some View {
        switch ranking {
        case .batteryUsed:
            HistoryText.appUse(joules: app.joules, share: app.share, rate: rate)
        case .whileRunning:
            if let watts = app.runningWatts {
                Text("\(Text(HistoryText.watts(watts)).foregroundStyle(.primary).fontWeight(.medium)) over \(HistoryText.duration(app.runningSeconds))")
            }
        }
    }

    private var accessibilityValue: String {
        if ranking == .whileRunning, let watts = app.runningWatts {
            return String(localized: "Draws \(HistoryText.watts(watts)) while running, over \(HistoryText.duration(app.runningSeconds))")
        }
        var parts = [String]()
        if let use = HistoryText.batteryUse(joules: app.joules, rate: rate) { parts.append(String(localized: "Used about \(use) of the battery")) }
        parts.append(String(localized: "\(HistoryText.share(app.share)) of what apps used"))
        return parts.joined(separator: ", ")
    }
}

/// "Display & System 9% of battery" and "While Asleep 3% of battery", under the apps: the rest of the battery used,
/// so the rows add up to it. Not buttons: there's no app behind them.
struct RestRankRow: View {
    let row: RestRow.Row
    let appShare: Double?
    let fraction: Double

    private var points: Double { row.points }

    var body: some View {
        HStack(spacing: 10) {
            RestRow.icon(row.kind, size: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(RestRow.title(row.kind))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    HistoryText.appUse(points: points, share: 0)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                ShareBar(fraction: fraction, tint: Color.secondary.opacity(0.6))
            }
            // Room for the apps' chevrons, so the numbers line up.
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .hidden()
        }
        .help(RestRow.help(row.kind, appShare: appShare))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(RestRow.title(row.kind)))
        .accessibilityValue(Text("Used about \(HistoryText.batteryPoints(points)) of the battery. \(RestRow.help(row.kind, appShare: appShare))"))
    }
}

/// A thin bar for an app's share, on a faint track so a short one still reads as part of something.
private struct ShareBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        Capsule()
            .fill(.quaternary.opacity(0.6))
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(tint)
                        .frame(width: max(proxy.size.width * fraction, 4))
                }
            }
    }
}
