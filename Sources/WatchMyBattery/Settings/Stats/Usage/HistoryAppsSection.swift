import BatteryKit
import SwiftUI

/// Stats › Usage's apps, ranked by the battery they used or by what they draw while running, then the rest of the
/// battery used (Display & System, and while asleep), so they add up to it. Click an app for its page.
struct HistoryAppsSection: View {
    /// The period's report, or the picked day's (or week's).
    let report: UsageReport
    /// The picked day's (or week's) name; `nil` for the whole period.
    let periodName: String?
    @Binding var ranking: HistoryPane.AppRanking
    @Binding var showsAllApps: Bool
    let open: (String) -> Void

    /// How many apps show before "Show All".
    private static let appCount = 10

    var body: some View {
        // The report's own rate, the one its ledger adds up with: the panel says the same for the same time.
        let rate = report.ledger.rate
        let apps =
            switch ranking {
            case .batteryUsed: report.apps
            case .whileRunning:
                report.apps.filter { $0.runningWatts != nil }.sorted { ($0.runningWatts ?? 0, $1.id) > ($1.runningWatts ?? 0, $0.id) }
            }
        Section {
            if apps.isEmpty {
                Text(
                    report.apps.isEmpty
                        ? (report.sampledSeconds > 0 ? "No app used much battery." : "Apps show up here once they've been measured on battery.")
                        : "No app has run long enough on battery to compare yet."
                )
                .foregroundStyle(.secondary)
            } else {
                let shown = showsAllApps ? apps : Array(apps.prefix(Self.appCount))
                switch ranking {
                case .batteryUsed:
                    let most = apps.first?.joules ?? 1
                    ForEach(shown) { app in
                        AppRankRow(app: app, fraction: most > 0 ? app.joules / most : 0, rate: rate, ranking: ranking) { open(app.id) }
                    }
                    ForEach(RestRow.rows(report.ledger)) { row in
                        RestRankRow(row: row, appShare: report.ledger.appShare, fraction: most > 0 ? min(row.joules / most, 1) : 0)
                    }
                case .whileRunning:
                    let most = apps.first?.runningWatts ?? 1
                    ForEach(shown) { app in
                        AppRankRow(app: app, fraction: most > 0 ? (app.runningWatts ?? 0) / most : 0, rate: rate, ranking: ranking) { open(app.id) }
                    }
                }
                if apps.count > Self.appCount {
                    Button(showsAllApps ? String(localized: "Show Fewer") : String(localized: "Show All \(apps.count) Apps")) {
                        withAnimation(.snappy) { showsAllApps.toggle() }
                    }
                    .buttonStyle(.link)
                }
            }
        } header: {
            HStack {
                if let periodName {
                    Text("Apps · \(periodName)")
                } else {
                    Text("Apps")
                }
                Spacer()
                Picker("Rank By", selection: $ranking.animation(.snappy(duration: 0.25))) {
                    Text("Battery Used").tag(HistoryPane.AppRanking.batteryUsed)
                    Text("While Running").tag(HistoryPane.AppRanking.whileRunning)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .help(
                    "Battery Used: how much of the battery each app used in all. While Running: what each draws in the hours it runs, to compare apps fairly.")
            }
        } footer: {
            footnote(rate: rate)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// What the numbers are, and how they add up.
    private func footnote(rate: Double?) -> Text {
        switch ranking {
        case .whileRunning:
            return Text(
                "What each app draws, on average, in the hours it runs on battery: whether it's open all day or for an hour, the heavier app is higher. Apps that ran less than half an hour aren't compared yet."
            )
        case .batteryUsed:
            guard rate != nil else {
                return Text(
                    "Measured every few minutes on battery. Each app's share of what the apps used; how much of the battery that was shows once there's more history."
                )
            }
            let measured = Text("Measured every few minutes on battery: about how much of a full battery each app used.")
            let kinds = Set(RestRow.rows(report.ledger).map(\.kind))
            guard !kinds.isEmpty else { return measured }
            let used = HistoryText.batteryPoints(report.ledger.drained)
            let rest =
                kinds.contains(.asleep)
                ? Text(
                    "With Display & System (the screen, Wi‑Fi and the other hardware, macOS's own work, and apps too small to list) and what went while the Mac slept, they add up to all the battery used: \(used)."
                )
                : Text(
                    "With Display & System (the screen, Wi‑Fi and the other hardware, macOS's own work, and apps too small to list), they add up to all the battery used: \(used)."
                )
            return Text("\(measured) \(rest)")
        }
    }
}
