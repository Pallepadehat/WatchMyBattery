import AppKit
import BatteryKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

/// Stats › Health's list: the readings right now, then a row for each sign with its page behind it.
struct VitalsOverview: View {
    let model: AppModel
    let reports: VitalsReports?
    let periodPicker: VitalsPeriodPicker
    let open: (VitalsPage) -> Void

    var body: some View {
        Form {
            if !model.battery.snapshot.hasBattery {
                Section {
                    Text("This Mac has no battery.")
                        .foregroundStyle(.secondary)
                }
            } else {
                RightNowSection(model: model)

                if model.settings.recordsHistory {
                    historySection
                    longevitySection
                    Section {
                        VitalsExportRow(model: model)
                    }
                } else {
                    HistoryOffSection(model: model)
                }
            }
        }
    }

    private var historySection: some View {
        Section {
            rows(VitalsPage.history)
        } header: {
            HStack {
                Text("History")
                Spacer()
                periodPicker
            }
        } footer: {
            Text("Read every five minutes, plugged in or not, and kept as long as the history. Health is read once a day and kept for good.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var longevitySection: some View {
        Section {
            rows(VitalsPage.longevity)
        } header: {
            Text("Longevity")
        } footer: {
            Text("How the battery is ageing, and what wears it. Its capacity, cells and resistance are kept a day at a time, for good.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func rows(_ pages: [VitalsPage]) -> some View {
        ForEach(pages) { page in
            VitalsRow(page: page, summary: reports.flatMap { page.summary(in: $0) }, values: reports.map { page.sparkline(in: $0) } ?? []) {
                open(page)
            }
        }
    }
}

/// The readings as they are, refreshed while the pane is open; a view of its own so only it redraws for them.
private struct RightNowSection: View {
    let model: AppModel

    var body: some View {
        Section {
            MetricRow(metrics: metrics)
                .padding(.vertical, 4)
        } header: {
            Text("Right Now")
        }
    }

    private var metrics: [MetricItem] {
        let readings = model.battery.readings
        let health = model.battery.health
        var metrics = [
            MetricItem(
                title: Text("Temperature"), value: readings?.temperature.map { VitalsText.temperature($0) } ?? "–",
                color: warmthColor(readings?.warmth), help: Text("The battery's own temperature. Around 35 °C while charging is normal.")),
            MetricItem(title: Text("Voltage"), value: readings?.voltage.map { VitalsText.volts($0) } ?? "–"),
        ]
        if let watts = readings?.batteryWatts, abs(watts) >= 0.1 {
            metrics.append(
                MetricItem(
                    title: watts > 0 ? Text("Charging") : Text("Discharging"), value: VitalsText.watts(abs(watts)), color: watts > 0 ? .green : .primary,
                    help: Text("What's going into the battery, or coming out of it.")))
        } else {
            metrics.append(MetricItem(title: Text("Battery"), value: String(localized: "Resting"), help: Text("Neither charging nor running the Mac.")))
        }
        metrics.append(MetricItem(title: Text("Maximum Capacity"), value: health?.maximumCapacity.map { VitalsText.percent($0) } ?? "–"))
        metrics.append(MetricItem(title: Text("Cycles"), value: health?.cycleCount?.formatted() ?? "–"))
        return metrics
    }

    private func warmthColor(_ warmth: BatteryReadings.Warmth?) -> Color {
        switch warmth {
        case .hot: .red
        case .warm: .orange
        default: .primary
        }
    }
}

/// A row in Stats › Health's list, like a row in System Settings: an icon, a name over a line about it, a sparkline,
/// and a chevron to its page.
private struct VitalsRow: View {
    let page: VitalsPage
    let summary: String?
    let values: [Double]
    let open: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                SettingIcon(symbol: page.symbol, color: page.color, size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(page.title)
                    Text(summary ?? String(localized: "No readings in this time yet."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .monospacedDigit()
                }
                Spacer(minLength: 12)
                VitalsSparkline(values: values, tint: page.color)
                    .frame(width: 72, height: 24)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isHovered ? .secondary : .tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(page.title))
        .accessibilityValue(summary ?? "")
        .accessibilityAddTraits(.isButton)
    }
}

/// A small line of the averages, with no axes: the shape of the period at a glance.
private struct VitalsSparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        if values.count >= 2, let low = values.min(), let high = values.max() {
            let pad = max((high - low) * 0.15, abs(high) * 0.005, 0.01)
            Chart(values.indices, id: \.self) { index in
                AreaMark(x: .value("Index", index), yStart: .value("Bottom", low - pad), yEnd: .value("Value", values[index]))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.linearGradient(colors: [tint.opacity(0.3), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Index", index), y: .value("Value", values[index]))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(tint)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: (low - pad)...(high + pad))
            .chartLegend(.hidden)
            .accessibilityHidden(true)
        } else {
            Color.clear
        }
    }
}

/// Exporting the vitals as CSV, a row an hour.
private struct VitalsExportRow: View {
    let model: AppModel
    @State private var failure: String?

    var body: some View {
        LabeledContent {
            Button("Export…", action: export)
                .disabled(model.history.vitals.isEmpty)
        } label: {
            SettingLabel("Export Battery Vitals", symbol: "square.and.arrow.up.fill", color: .blue) {
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(InlineIconLabelStyle(color: .orange))
                } else {
                    Text("A row for every hour, for a spreadsheet: temperature, voltage, power, charge level and health.")
                }
            }
        }
    }

    private func export() {
        failure = nil
        let panel = NSSavePanel()
        panel.nameFieldStringValue = HistoryExport.suggestedFileName(.vitalsCSV)
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try model.history.export(.vitalsCSV, sleeps: model.sleep.log).write(to: url, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            failure = error.localizedDescription
        }
    }
}
