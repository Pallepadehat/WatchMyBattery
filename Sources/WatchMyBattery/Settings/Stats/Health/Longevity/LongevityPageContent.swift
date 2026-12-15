import BatteryKit
import SwiftUI

/// A longevity page's numbers and chart, under its header in ``VitalsDetail``.
struct LongevityPageContent: View {
    let page: VitalsPage
    let reports: LongevityReports
    /// The vitals' report for the same period, for the capacity's chart.
    let vitals: VitalsReport
    let start: Date
    let end: Date

    var body: some View {
        switch page {
        case .capacity: CapacityContent(reports: reports, vitals: vitals)
        case .cells: CellsContent(reports: reports, start: start, end: end)
        case .resistance: ResistanceContent(reports: reports, start: start, end: end)
        case .stress: StressContent(report: reports.stress)
        case .depth: DepthContent(depth: reports.depth)
        default: EmptyView()
        }
    }
}

// MARK: - Capacity

/// What it was made to hold, what it holds now, and when it reaches 80%.
private struct CapacityContent: View {
    let reports: LongevityReports
    let vitals: VitalsReport

    var body: some View {
        MetricRow(metrics: holding)
        Divider()
        MetricRow(metrics: outlook)
        if vitals.granularity != .hour {
            Divider()
            HealthChart(report: vitals)
        }
    }

    private var holding: [MetricItem] {
        var metrics: [MetricItem] = []
        if let design = reports.designCapacity {
            metrics.append(
                MetricItem(
                    title: Text("Made to Hold"), value: LongevityText.milliampHours(design),
                    unit: Text(verbatim: LongevityText.wattHours(reports.wattHours(design)))))
        }
        if let nominal = reports.nominalCapacity {
            metrics.append(
                MetricItem(
                    title: Text("Holds Now"), value: LongevityText.milliampHours(nominal),
                    unit: Text(verbatim: LongevityText.wattHours(reports.wattHours(nominal)))))
        }
        if let ratio = reports.pack?.capacityRatio {
            metrics.append(
                MetricItem(
                    title: Text("Battery's Own Figure"), value: VitalsText.percent(ratio, digits: 1),
                    help: Text("What it holds now against what it was made to hold, before macOS rounds it into its maximum capacity.")))
        }
        if metrics.isEmpty {
            metrics.append(MetricItem(title: Text("Capacity"), value: "–", help: Text("This battery doesn't report its capacity.")))
        }
        return metrics
    }

    private var outlook: [MetricItem] {
        let trend = reports.capacityTrend
        var metrics = [
            MetricItem(
                title: Text("Reaches \(VitalsText.percent(CapacityTrend.threshold))"), value: outlookText(trend.outlook), help: outlookHelp(trend.outlook))
        ]
        if let wear = trend.wearPerMonth, wear > 0 {
            metrics.append(MetricItem(title: Text("Wear a Month"), value: LongevityText.points(wear)))
        }
        if let cycles = trend.cyclesPerMonth {
            metrics.append(MetricItem(title: Text("Cycles a Month"), value: VitalsText.number(cycles, digits: cycles < 10 ? 1 : 0)))
        }
        if let wear = trend.wearPer100Cycles, wear > 0 {
            metrics.append(MetricItem(title: Text("Wear per 100 Cycles"), value: LongevityText.points(wear)))
        }
        return metrics
    }

    private func outlookText(_ outlook: CapacityTrend.Outlook) -> String {
        switch outlook {
        case .reaches(let date): LongevityText.month(date)
        case .reached: String(localized: "Already")
        case .steady: String(localized: "Not in sight")
        case .unknown: "–"
        }
    }

    private func outlookHelp(_ outlook: CapacityTrend.Outlook) -> Text {
        switch outlook {
        case .reaches: Text("At the pace the capacity has fallen over the last months. It's redrawn every day.")
        case .reached: Text("The maximum capacity is at or below \(VitalsText.percent(CapacityTrend.threshold)).")
        case .steady: Text("The capacity has barely moved over the last months.")
        case .unknown: Text("It takes a month of daily health readings to tell.")
        }
    }
}

// MARK: - Cells

/// Each cell's voltage now, the gap at rest day by day, and a heads-up when it's wide.
private struct CellsContent: View {
    let reports: LongevityReports
    let start: Date
    let end: Date

    var body: some View {
        if case .uneven(let gap) = reports.cellBalance {
            Label {
                Text(
                    "At rest, the cells have been \(LongevityText.millivolts(gap)) apart over the last few days, where a healthy battery's stay within a few hundredths of a volt. It can be an early sign of a weak cell. If it keeps growing, or the battery doesn't last as it did, have it checked."
                )
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            .font(.callout)
        }
        MetricRow(metrics: metrics)
        Divider()
        LongevityTrendChart(
            trend: reports.cellGap, start: start, end: end, tint: VitalsPage.cells.color, convert: { $0 * 1000 },
            format: { VitalsText.number($0, digits: 0) + " mV" }, threshold: CellBalance.unevenFrom,
            empty: Text("The gap is read every five minutes while the battery rests: neither charging nor running the Mac."))
    }

    private var metrics: [MetricItem] {
        var metrics: [MetricItem] = []
        if let pack = reports.pack, !pack.cellVoltages.isEmpty {
            for (index, volts) in pack.cellVoltages.enumerated() {
                metrics.append(MetricItem(title: Text("Cell \(index + 1)"), value: VitalsText.volts(volts, digits: 3)))
            }
        }
        if let recent = reports.cellGap.recent {
            let uneven = recent >= CellBalance.unevenFrom
            metrics.append(
                MetricItem(
                    title: Text("Gap at Rest"), value: LongevityText.millivolts(recent), color: uneven ? .orange : .primary,
                    help: Text("The average gap between the highest and lowest cell at rest over the last week with readings.")))
        }
        if metrics.isEmpty {
            metrics.append(MetricItem(title: Text("Cells"), value: "–", help: Text("This battery doesn't report its cells.")))
        }
        return metrics
    }
}

// MARK: - Resistance

/// The resistance now, against when it was first measured, and day by day.
private struct ResistanceContent: View {
    let reports: LongevityReports
    let start: Date
    let end: Date

    var body: some View {
        MetricRow(metrics: metrics)
        Divider()
        LongevityTrendChart(
            trend: reports.resistance, start: start, end: end, tint: VitalsPage.resistance.color, convert: { $0 * 1000 },
            format: { VitalsText.number($0, digits: 0) + " mΩ" },
            empty: Text("It's worked out on battery, when the Mac's draw jumps between two readings. It takes a little use to start."))
    }

    private var metrics: [MetricItem] {
        let trend = reports.resistance
        var metrics: [MetricItem] = []
        if let recent = trend.recent {
            metrics.append(
                MetricItem(
                    title: Text("Lately"), value: LongevityText.milliohms(recent),
                    help: Text("The average over the last week with readings, for the whole battery.")))
        }
        if let first = trend.first, let since = trend.firstDay, trend.change != nil {
            metrics.append(MetricItem(title: Text("First Measured"), value: LongevityText.milliohms(first), unit: Text(verbatim: LongevityText.month(since))))
        }
        if let change = trend.change {
            metrics.append(MetricItem(title: Text("Change"), value: LongevityText.change(change), color: change > 0.15 ? .orange : .primary))
        }
        if let change = reports.gaugeResistance.change {
            metrics.append(
                MetricItem(
                    title: Text("Battery's Own Figure"), value: LongevityText.change(change),
                    help: Text("How the resistance the battery's own controller works out has changed since WatchMyBattery started noting it.")))
        }
        if metrics.isEmpty { metrics.append(MetricItem(title: Text("Lately"), value: "–")) }
        return metrics
    }
}

// MARK: - Stress

/// The score, the time full and warm in a typical day, and what the charge limit saved.
private struct StressContent: View {
    let report: StressReport

    var body: some View {
        MetricRow(metrics: metrics)
        Divider()
        StressChart(report: report)
    }

    private var metrics: [MetricItem] {
        guard let score = report.score, let level = report.level, report.whole.covered > 0 else {
            return [MetricItem(title: Text("Score"), value: "–")]
        }
        let days = report.whole.covered / (24 * 3600)
        var metrics = [
            MetricItem(
                title: Text("Score"), value: score.formatted(), unit: Text(verbatim: level.title), color: level.color,
                help: Text("0 to 100, from the time full or warm in a typical day: 16 hours of it scores 100."))
        ]
        metrics.append(MetricItem(title: Text("Full a Day"), value: HistoryText.duration(report.whole.full / days)))
        metrics.append(MetricItem(title: Text("Warm a Day"), value: HistoryText.duration(report.whole.warm / days)))
        if report.whole.heldBelowFull >= 60 {
            metrics.append(
                MetricItem(
                    title: Text("Saved by the Limit"), value: HistoryText.duration(report.whole.heldBelowFull), color: .green,
                    help: Text("Time held at a charge limit below full, that it would otherwise have spent full.")))
        }
        return metrics
    }
}

extension StressReport.Level {
    var color: Color {
        switch self {
        case .low: .green
        case .moderate: .orange
        case .high: .red
        }
    }
}

// MARK: - Depth

/// How deep the discharges went, and the cycles they made up.
private struct DepthContent: View {
    let depth: DischargeDepth

    var body: some View {
        MetricRow(metrics: metrics)
        Divider()
        DepthHistogram(depth: depth)
        if !depth.cycles.isEmpty, depth.cycles.contains(where: { !$0.parts.isEmpty }) {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Charge Cycles")
                    .font(.callout.weight(.semibold))
                Text("A cycle is a whole battery used, in pieces: each piece is one discharge.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                CycleBars(cycles: depth.cycles)
            }
        }
    }

    private var metrics: [MetricItem] {
        guard let average = depth.averageDepth else { return [MetricItem(title: Text("Discharges"), value: "–")] }
        var metrics = [
            MetricItem(title: Text("Discharges"), value: depth.discharges.formatted()),
            MetricItem(title: Text("Average Depth"), value: VitalsText.percent(average / 100)),
        ]
        if let deep = depth.deepShare {
            metrics.append(
                MetricItem(
                    title: Text("Below \(VitalsText.percent(Double(DischargeDepth.deepBelow) / 100))"), value: VitalsText.percent(deep), unit: Text("of them"),
                    color: deep > 0.25 ? .orange : .primary,
                    help: Text(
                        "The share of discharges that took the battery below \(VitalsText.percent(Double(DischargeDepth.deepBelow) / 100)), the deep ones.")))
        }
        return metrics
    }
}
