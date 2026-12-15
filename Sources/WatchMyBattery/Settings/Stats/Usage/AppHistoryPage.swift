import BatteryKit
import SwiftUI

/// One app's history: what it cost, when it runs, and how that's changing.
struct AppHistoryPage: View {
    let model: AppModel
    let key: String
    let back: () -> Void

    private enum ChartMode: Hashable {
        case days
        case hours
    }

    @State private var report: AppUsageReport?
    @State private var selection: Date?
    @State private var mode = ChartMode.days
    @State private var hasLoaded = false

    var body: some View {
        let period = model.settings.historyPeriod.limited(to: model.settings.historyRetention)
        Form {
            Section {
                if let report {
                    VStack(alignment: .leading, spacing: 16) {
                        AppHistoryHeader(report: report)
                        MetricRow(metrics: metrics(report, period: period))
                        Divider()
                        chartHeader(report)
                        switch mode {
                        case .days:
                            AppUsageBars(report: report, tint: AppLook.of(report.app).tint, selection: $selection)
                                .transition(.opacity)
                        case .hours:
                            AppHourOfDayChart(report: report, tint: AppLook.of(report.app).tint)
                                .transition(.opacity)
                        }
                    }
                    .padding(.vertical, 4)
                } else if hasLoaded {
                    Text("There's no history for this app any more.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    StatsBackButton(title: "All Apps", help: "Back to every app (⌘[)", action: back)
                    Spacer()
                    HistoryPeriodPicker(model: model)
                }
            }

            if let report {
                Section {
                    if let first = report.firstSeen {
                        LabeledContent("First Measured", value: first.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let last = report.lastSeen {
                        LabeledContent("Last Measured") {
                            Text(last, format: .relative(presentation: .named))
                        }
                    }
                    if let bundleIdentifier = report.app.bundleIdentifier {
                        Toggle(isOn: hidden(bundleIdentifier)) {
                            Text("Hide from the Battery")
                            Text("It never gets a slice in the panel. Its history is still kept.")
                        }
                    }
                }
            }
        }
        .onExitCommand(perform: back)
        .task(id: ReportKey(key: key, period: period, revision: model.history.revision)) {
            let now = Date()
            report = model.history.profile.appReport(for: key, from: period.start(endingAt: now), to: now, granularity: period.granularity)
            hasLoaded = true
            if let selection, !(report?.periods.contains { $0.start == selection } ?? false) { self.selection = nil }
        }
    }

    private struct ReportKey: Equatable {
        let key: String
        let period: HistoryPeriod
        let revision: Int
    }

    private func hidden(_ bundleIdentifier: String) -> Binding<Bool> {
        Binding(
            get: { model.settings.isExcluded(bundleIdentifier: bundleIdentifier) },
            set: { hides in
                if hides {
                    model.settings.exclude(bundleIdentifier: bundleIdentifier)
                    model.usage.excludedApps = Set(model.settings.excludedApps)
                } else {
                    model.removeExclusion(bundleIdentifier)
                }
            })
    }

    private func metrics(_ report: AppUsageReport, period: HistoryPeriod) -> [MetricItem] {
        [
            HistoryText.batteryUse(joules: report.joules, rate: report.rate).map {
                MetricItem(title: Text("Battery Used"), value: $0, help: Text("About how much of a full battery it used."))
            } ?? MetricItem(title: Text("Share"), value: HistoryText.share(report.share), unit: Text("of apps")),
            MetricItem(
                title: Text("While Running"), value: report.runningWatts.map(HistoryText.watts) ?? "–",
                unit: report.runningWatts == nil ? nil : Text("over \(HistoryText.duration(report.runningSeconds))"),
                help: report.runningWatts == nil
                    ? Text("Shows once it's run for half an hour on battery.")
                    : Text("What it draws, on average, in the hours it runs on battery: to compare it fairly with apps that run more or less often.")),
            MetricItem(title: Text("Active"), value: report.activeDays.formatted(), unit: Text("of \(report.dayCount) days")),
            trend(report, period: period),
        ]
    }

    private func trend(_ report: AppUsageReport, period: HistoryPeriod) -> MetricItem {
        guard let change = report.change else {
            return MetricItem(title: Text("Trend"), value: "–", help: Text("Not enough measured before to compare."))
        }
        let amount = abs(change).formatted(.percent.precision(.fractionLength(0)))
        let help = Text("\(HistoryText.change(change)) \(Text(period.before))")
        if change >= 0.1 { return MetricItem(title: Text("Trend"), value: amount, symbol: "arrow.up.right", color: .orange, help: help) }
        if change <= -0.1 { return MetricItem(title: Text("Trend"), value: amount, symbol: "arrow.down.right", color: .green, help: help) }
        return MetricItem(title: Text("Trend"), value: String(localized: "Steady"), help: help)
    }

    /// "Each Day | Through the Day", and what the chart says right now.
    private func chartHeader(_ report: AppUsageReport) -> some View {
        HStack(alignment: .center) {
            Picker("Chart", selection: $mode.animation(.snappy(duration: 0.25))) {
                Text(report.granularity == .week ? "Each Week" : "Each Day").tag(ChartMode.days)
                Text("Through the Day").tag(ChartMode.hours)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            Spacer(minLength: 12)
            chartCaption(report)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .monospacedDigit()
        }
    }

    @ViewBuilder private func chartCaption(_ report: AppUsageReport) -> some View {
        switch mode {
        case .days:
            if let period = report.periods.first(where: { $0.start == selection }) {
                let name = HistoryText.periodName(period.start, granularity: report.granularity)
                Text("\(Text(name).foregroundStyle(.primary))  \(periodCost(period, rate: report.rate))")
            } else {
                Text(report.rate == nil ? "Energy it used" : "Battery it used")
            }
        case .hours:
            if let hour = report.busiestHour {
                Text("Busiest around \(HistoryText.hourOfDay(hour))")
            } else if report.hoursOfDay.contains(where: { $0.watts != nil }) {
                Text("No hour stands out")
            } else {
                Text("Not measured at enough times of day yet")
            }
        }
    }

    private func periodCost(_ period: AppUsageReport.Period, rate: Double?) -> String {
        if period.joules <= 0 { return String(localized: "not used") }
        if let use = HistoryText.batteryUse(joules: period.joules, rate: rate) { return use }
        return (period.joules / 3600).formatted(.number.precision(.significantDigits(2))) + " Wh"
    }
}

/// The app's icon and name, and its place among the others.
private struct AppHistoryHeader: View {
    let report: AppUsageReport

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: AppLook.of(report.app).icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(report.app.name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                Text(standing)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var standing: String {
        guard let rank = report.rank else { return String(localized: "Not measured using the battery in this time") }
        return String(localized: "\(HistoryText.share(report.share)) of what apps used · #\(rank) of \(report.appCount)")
    }
}
