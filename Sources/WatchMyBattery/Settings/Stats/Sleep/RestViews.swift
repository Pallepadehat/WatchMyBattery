import BatteryKit
import SwiftUI

/// How fast the battery goes with the lid closed and with the display off, beside normal use.
struct RestSection: View {
    let report: HiddenDrainReport

    var body: some View {
        Section {
            let fastest = RestState.allCases.compactMap { report.rest[$0]?.perHour }.max()
            if let fastest {
                ForEach(RestState.allCases, id: \.self) { state in
                    RestRateRow(state: state, use: report.rest[state], fastest: fastest, timesSlower: report.timesSlower(in: state))
                }
            } else {
                Text("Shows after half an hour on battery.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("How Fast It Drains")
        } footer: {
            StatsFootnote("On battery, over the last 7 days. With the lid closed and an external display on, your Mac is in use.")
        }
    }
}

private struct RestRateRow: View {
    let state: RestState
    let use: RestUse?
    let fastest: Double
    let timesSlower: Double?

    var body: some View {
        HStack(spacing: 10) {
            SettingIcon(symbol: state.symbol, color: state.color, size: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(state.title)
                    if let use, use.perHour != nil {
                        Text("over \(HistoryText.duration(use.seconds))")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 8)
                    if let timesSlower, timesSlower >= 1.5 {
                        Text("\(timesSlower.formatted(.number.precision(.fractionLength(timesSlower < 10 ? 1 : 0))))× slower")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let rate = use?.perHour {
                        Text(RestText.rate(rate))
                            .fontWeight(.medium)
                            .monospacedDigit()
                    } else {
                        Text("Not enough yet")
                            .foregroundStyle(.tertiary)
                    }
                }
                ShareBar(fraction: (use?.perHour ?? 0) / max(fastest, 0.01), tint: use?.perHour == nil ? .clear : state.color)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

enum RestText {
    /// "0.7%/h": how fast the battery goes.
    static func rate(_ perHour: Double) -> String {
        String(localized: "\(perHour.formatted(.number.precision(.fractionLength(1))))%/h")
    }
}

extension RestState {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .inUse: "In Use"
        case .displayOff: "Display Off"
        case .lidClosed: "Lid Closed"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .inUse: "macbook"
        case .displayOff: "display"
        case .lidClosed: "moon.fill"
        }
    }

    fileprivate var color: Color {
        switch self {
        case .inUse: .blue
        case .displayOff: .gray
        case .lidClosed: .purple
        }
    }
}

/// How long each app kept the Mac awake over the last week, longest first.
struct KeptAwakeSection: View {
    let awake: [HiddenDrainLog.Awake]

    private static let limit = 8

    var body: some View {
        if let longest = awake.first?.seconds {
            Section {
                ForEach(awake.prefix(Self.limit)) { entry in
                    let isTool = entry.key.hasPrefix("process:")
                    let look = AppLook.of(.init(name: entry.name, bundleIdentifier: isTool ? nil : entry.key))
                    IconBarRow(icon: look.icon, tint: look.tint, name: entry.name, fraction: entry.seconds / max(longest, 1)) {
                        Text(HistoryText.duration(entry.seconds))
                    }
                }
            } header: {
                Text("Kept It Awake, Last 7 Days")
            } footer: {
                StatsFootnote("Counted while your Mac was awake, on battery or not. Turn on Kept Awake for Hours in Notifications for a heads-up.")
            }
        }
    }
}
