import BatteryKit
import SwiftUI

/// Stats › Usage's list: the week, the period's battery use with a bar for each day (or week), and the apps. Click a bar
/// for that day's numbers and apps.
struct HistoryOverview: View {
    let model: AppModel
    let open: (String) -> Void

    @State private var report: UsageReport?
    /// A bar picked in the chart, by its start: the numbers and apps are that day's (or week's) then.
    @State private var selection: Date?
    /// The picked bar's own report, worked out when it's picked rather than every time the pane draws.
    @State private var picked: UsageReport?
    @State private var showsAllApps = false
    @State private var now = Date()
    /// How the apps are ranked: by how much of the battery they used, or by what they draw while running.
    @State private var ranking = HistoryPane.previewRanking

    var body: some View {
        let settings = model.settings
        let period = settings.historyPeriod.limited(to: settings.historyRetention)
        Form {
            if settings.recordsHistory {
                WeekSummarySection(model: model, open: open)

                batteryUseSection

                if let report {
                    HistoryAppsSection(
                        report: picked ?? report, periodName: pickedPeriod.map { HistoryText.periodName($0.start, granularity: report.granularity) },
                        ranking: $ranking, showsAllApps: $showsAllApps, open: open)
                }
            } else {
                HistoryOffSection(model: model)
            }
        }
        .task(id: ReportKey(period: period, revision: model.history.revision, day: Calendar.current.startOfDay(for: now))) {
            report = model.history.profile.report(from: period.start(endingAt: now), to: now, granularity: period.granularity)
            if let selection, !(report?.periods.contains { $0.start == selection } ?? false) { self.selection = nil }
            updatePicked()
        }
        .task {
            // The day changes under an open window now and then; a minute's lag is fine.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
                now = Date()
            }
        }
        .onChange(of: selection) {
            updatePicked()
            showsAllApps = false
        }
        .onChange(of: period) {
            selection = nil
            showsAllApps = false
        }
    }

    private struct ReportKey: Equatable {
        let period: HistoryPeriod
        let revision: Int
        let day: Date
    }

    /// The period's numbers, or the picked day's, over a bar for each day (or week).
    private var batteryUseSection: some View {
        Section {
            if let report {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .bottom) {
                        MetricRow(metrics: metrics(report))
                        Spacer(minLength: 8)
                        if selection != nil {
                            Button("Show All") { withAnimation(.snappy(duration: 0.25)) { selection = nil } }
                                .controlSize(.small)
                        }
                    }
                    BatteryUseChart(report: report, selection: $selection)
                }
                .padding(.vertical, 4)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, minHeight: 190)
            }
        } header: {
            HStack {
                Text("Battery Use")
                Spacer()
                HistoryPeriodPicker(model: model)
            }
        }
    }

    // MARK: - The picked day

    private var pickedPeriod: UsageReport.Period? { report?.periods.first { $0.start == selection } }

    private func updatePicked() {
        guard let period = pickedPeriod else {
            picked = nil
            return
        }
        picked = model.history.profile.report(from: period.start, to: period.end, granularity: .hour)
    }

    // MARK: - Figures

    /// The period's numbers, or the picked day's.
    private func metrics(_ report: UsageReport) -> [MetricItem] {
        if let period = pickedPeriod {
            return [
                MetricItem(
                    title: Text(HistoryText.periodName(period.start, granularity: report.granularity)), value: HistoryText.duration(period.batterySeconds),
                    unit: Text("on battery")),
                MetricItem(title: Text("Battery Used"), value: HistoryText.points(Double(period.drained))),
            ]
        }
        return [
            MetricItem(
                title: Text("Daily Average"), value: report.averageDay.map { HistoryText.duration($0.batterySeconds) } ?? "–",
                unit: Text("on battery")),
            MetricItem(title: Text("Used a Day"), value: report.averageDay.map { HistoryText.points($0.drained) } ?? "–"),
            MetricItem(title: Text("Total"), value: HistoryText.duration(report.batterySeconds), unit: batteryUsed(report)),
        ]
    }

    /// "· 910% of battery": everything the battery gave over the stretch, in percentage points.
    private func batteryUsed(_ report: UsageReport) -> Text? {
        guard report.drained > 0 else { return nil }
        return Text("· \(HistoryText.points(Double(report.drained))) of battery")
    }
}

/// 7D, 14D, … as far back as the history is kept.
struct HistoryPeriodPicker: View {
    let model: AppModel

    var body: some View {
        let available = HistoryPeriod.available(keeping: model.settings.historyRetention)
        Picker(
            "Period",
            selection: Binding(
                get: { model.settings.historyPeriod.limited(to: model.settings.historyRetention) },
                set: { period in withAnimation(.snappy(duration: 0.25)) { model.settings.historyPeriod = period } })
        ) {
            ForEach(available) { period in
                Text(period.title).tag(period)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }
}
