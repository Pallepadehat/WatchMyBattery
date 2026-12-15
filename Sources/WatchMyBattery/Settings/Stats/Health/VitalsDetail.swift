import BatteryKit
import SwiftUI

/// A page behind one of Stats › Health's rows: its chart and numbers, what to show, and what it's about.
struct VitalsDetail: View {
    let model: AppModel
    let page: VitalsPage
    let reports: VitalsReports?
    let periodPicker: VitalsPeriodPicker
    /// Over time or through the day, for the pages that have both (temperature and power).
    @Binding var chartMode: VitalsPane.ChartMode
    @Binding var filter: VitalsFilter
    @Binding var compares: Bool
    let back: () -> Void

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    VitalsPageHeader(page: page, summary: reports.flatMap { page.summary(in: $0) })
                    if let reports, page.isLongevity, let longevity = reports.longevity {
                        LongevityPageContent(page: page, reports: longevity, vitals: reports.current, start: reports.start, end: reports.end)
                    } else if let reports {
                        VitalsPageContent(page: page, report: reports.current, previous: reports.previous, chartMode: chartMode)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity, minHeight: 160)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                HStack {
                    StatsBackButton(title: "Health", help: "Back to Health (⌘[)", action: back)
                    Spacer()
                    periodPicker
                }
            }

            if VitalsPage.history.contains(page), page != .health {
                optionsSection
            }
            if page == .cells {
                CellBalanceNotificationSection(model: model)
            }

            Section {
                Text(page.about)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("About")
            }
        }
        .onExitCommand(perform: back)
    }

    /// Which chart, which readings, and whether to compare with before.
    private var optionsSection: some View {
        Section {
            if page == .temperature || page == .power {
                Picker(selection: $chartMode.animation(.snappy(duration: 0.25))) {
                    Text("Over Time").tag(VitalsPane.ChartMode.overTime)
                    Text("Through the Day").tag(VitalsPane.ChartMode.throughTheDay)
                } label: {
                    SettingLabel("Chart", symbol: "chart.bar.fill", color: page.color)
                }
                .pickerStyle(.segmented)
            }
            Picker(selection: $filter.animation(.snappy(duration: 0.25))) {
                Text("All").tag(VitalsFilter.all)
                Text("On Battery").tag(VitalsFilter.onBattery)
                Text("Plugged In").tag(VitalsFilter.pluggedIn)
            } label: {
                SettingLabel("Readings", symbol: "line.3.horizontal.decrease", color: .blue)
            }
            .pickerStyle(.segmented)
            Toggle(isOn: $compares.animation(.snappy(duration: 0.25))) {
                SettingLabel("Compare with Before", symbol: "arrow.left.arrow.right", color: .gray) {
                    Text("The period before as a dashed line, and how much each number changed.")
                }
            }
        } header: {
            Text("Show")
        }
    }
}

/// A page's top: its icon, big, and its name over the line its row has.
private struct VitalsPageHeader: View {
    let page: VitalsPage
    let summary: String?

    var body: some View {
        HStack(spacing: 12) {
            SettingIcon(symbol: page.symbol, color: page.color, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(page.title)
                    .font(.title3.weight(.semibold))
                if let summary {
                    Text(summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A page's numbers, then its chart.
private struct VitalsPageContent: View {
    let page: VitalsPage
    let report: VitalsReport
    let previous: VitalsReport?
    let chartMode: VitalsPane.ChartMode

    var body: some View {
        switch page {
        case .temperature:
            MetricRow(metrics: VitalsMetrics.temperature(report, previous: previous))
            Divider()
            let warmFrom = VitalsText.displayTemperature(BatteryReadings.Warmth.warmFrom)
            switch chartMode {
            case .overTime:
                VitalsRangeChart(
                    report: report, previous: previous, stats: \.temperature, tint: page.color, convert: VitalsText.displayTemperature,
                    format: { VitalsText.temperature($0, digits: $1, converted: false) }, threshold: warmFrom, height: 190)
            case .throughTheDay:
                VitalsHourOfDayChart(
                    report: report, previous: previous, stats: \.temperature, tint: page.color, convert: VitalsText.displayTemperature,
                    format: { VitalsText.temperature($0, digits: $1, converted: false) }, threshold: warmFrom,
                    summary: report.warmestHour.map { Text("Warmest around \(HistoryText.hourOfDay($0))") })
            }
        case .level:
            MetricRow(metrics: VitalsMetrics.level(report, previous: previous))
            Divider()
            VitalsRangeChart(
                report: report, previous: previous, stats: \.level, tint: page.color, convert: { $0 }, format: { VitalsText.percent($0 / 100, digits: $1) },
                domain: 0...100, height: 190)
        case .power:
            MetricRow(metrics: VitalsMetrics.power(report, previous: previous))
            Divider()
            switch chartMode {
            case .overTime:
                PowerChart(report: report, previous: previous)
            case .throughTheDay:
                VitalsHourOfDayChart(
                    report: report, previous: previous, stats: \.system, tint: page.color, convert: { $0 }, format: { VitalsText.watts($0, digits: $1) },
                    summary: report.busiestHour.map { Text("Busiest around \(HistoryText.hourOfDay($0))") })
            }
        case .voltage:
            MetricRow(metrics: VitalsMetrics.voltage(report, previous: previous))
            Divider()
            VitalsRangeChart(
                report: report, previous: previous, stats: \.voltage, tint: page.color, convert: { $0 }, format: { VitalsText.volts($0, digits: $1) },
                height: 190)
        case .health:
            MetricRow(metrics: VitalsMetrics.health(report))
            if report.granularity != .hour {
                Divider()
                HealthChart(report: report)
            }
        case .capacity, .cells, .resistance, .stress, .depth:
            EmptyView()
        }
    }
}
