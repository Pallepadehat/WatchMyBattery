import BatteryKit
import Charts
import SwiftUI

/// A figure day by day (a cell gap, a resistance): a bar from the day's lowest to its highest reading, with a tick at
/// its average, like the vitals' charts.
struct LongevityTrendChart: View {
    let trend: LongevityTrend
    let start: Date
    let end: Date
    let tint: Color
    /// From what's recorded to what's shown (volts to millivolts, say).
    let convert: (Double) -> Double
    let format: (Double) -> String
    var threshold: Double?
    /// What the chart says while there's nothing to draw.
    let empty: Text

    @State private var hovered: Date?

    var body: some View {
        let picked = hovered.flatMap { date in trend.points.last { $0.day <= date } }
        VStack(alignment: .leading, spacing: 4) {
            HoverCaption(text: picked.map(caption))
            Chart {
                ForEach(trend.points) { point in
                    let isPicked = picked == nil || picked?.day == point.day
                    BarMark(
                        x: .value("Day", point.day, unit: .day), yStart: .value("Lowest", convert(point.low)),
                        yEnd: .value("Highest", max(convert(point.high), convert(point.low) + span * 0.012)), width: VitalsAxis.barWidth(trend.points.count)
                    )
                    .cornerRadius(2.5)
                    .foregroundStyle(tint.opacity(isPicked ? 0.75 : 0.25))
                    RectangleMark(
                        x: .value("Day", point.day, unit: .day), y: .value("Average", convert(point.mean)), width: VitalsAxis.barWidth(trend.points.count),
                        height: .fixed(2)
                    )
                    .foregroundStyle(Color.primary.opacity(isPicked ? 0.7 : 0.25))
                }
                if let threshold {
                    RuleMark(y: .value("Threshold", convert(threshold)))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(.orange.opacity(0.7))
                }
            }
            .chartXScale(domain: start...end)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        .foregroundStyle(Color.secondary)
                }
            }
            .chartYScale(domain: yDomain)
            .chartYAxis {
                AxisMarks(position: .trailing, values: VitalsAxis.ticks(in: yDomain).values) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(verbatim: format(number)).foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
            .chartXSelection(value: $hovered)
            .overlay {
                if trend.isEmpty { ChartEmptyText(text: empty) }
            }
            .frame(height: 170)
            .accessibilityElement(children: .ignore)
            .accessibilityValue(trend.recent.map { Text(verbatim: format(convert($0))) } ?? empty)
        }
    }

    private var yDomain: ClosedRange<Double> {
        let values = trend.points.flatMap { [convert($0.low), convert($0.high)] }
        return VitalsAxis.paddedDomain(values, including: threshold.map(convert))
    }

    private var span: Double { yDomain.upperBound - yDomain.lowerBound }

    private func caption(_ point: LongevityTrend.Point) -> Text {
        let name = Text(point.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).foregroundStyle(.primary)
        return Text("\(name)  average \(format(convert(point.mean))), \(format(convert(point.low)))–\(format(convert(point.high)))")
    }
}

/// Hours full, hours warm and hours held at a limit below full, in each day or week.
struct StressChart: View {
    let report: StressReport

    @State private var hovered: Date?

    private static let full = String(localized: "Full")
    private static let warm = String(localized: "Warm")
    private static let held = String(localized: "Held Below Full")

    var body: some View {
        let unit = report.granularity.calendarComponent
        let periods = report.periods
        let picked = hovered.flatMap { date in periods.firstIndex { $0.start <= date && date < $0.end } }
        VStack(alignment: .leading, spacing: 4) {
            HoverCaption(text: picked.map { caption(periods[$0]) })
            Chart {
                ForEach(periods.indices, id: \.self) { index in
                    let period = periods[index]
                    let opacity = picked == nil || picked == index ? 1.0 : 0.35
                    ForEach([(Self.full, period.full), (Self.warm, period.warm), (Self.held, period.heldBelowFull)], id: \.0) { series, seconds in
                        BarMark(x: .value("Time", period.start, unit: unit), y: .value("Hours", seconds / 3600), width: VitalsAxis.barWidth(periods.count))
                            .foregroundStyle(by: .value("Series", series))
                            .opacity(opacity)
                    }
                }
            }
            .chartForegroundStyleScale(domain: [Self.full, Self.warm, Self.held], range: [Color.red, .orange, .green.opacity(0.6)])
            .chartLegend(position: .top, alignment: .leading, spacing: 6)
            .chartXScale(domain: (periods.first?.start ?? Date())...(periods.last?.end ?? Date()))
            .chartXAxis {
                AxisMarks(values: HistoryAxis.dates(periods.map(\.start), granularity: report.granularity)) { _ in
                    AxisValueLabel(format: HistoryAxis.format(count: periods.count, granularity: report.granularity))
                        .foregroundStyle(Color.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let hours = value.as(Double.self) {
                            Text(verbatim: HistoryText.duration(hours * 3600)).foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
            .chartXSelection(value: $hovered)
            .overlay {
                if report.isEmpty { ChartEmptyText(text: Text("The battery's readings start a few minutes after WatchMyBattery opens.")) }
            }
            .frame(height: 190)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Stress"))
        }
    }

    private func caption(_ period: StressReport.Period) -> Text {
        let name = Text(VitalsAxis.name(start: period.start, granularity: report.granularity)).foregroundStyle(.primary)
        guard !period.isEmpty else { return Text("\(name)  no readings") }
        return Text(
            "\(name)  full \(HistoryText.duration(period.full)), warm \(HistoryText.duration(period.warm)), held below full \(HistoryText.duration(period.heldBelowFull))"
        )
    }
}

/// How many discharges went how deep, a bar for every ten points.
struct DepthHistogram: View {
    let depth: DischargeDepth

    var body: some View {
        Chart(depth.buckets) { bucket in
            BarMark(x: .value("Depth", "\(bucket.from)–\(bucket.to)"), y: .value("Discharges", bucket.count))
                .cornerRadius(3)
                .foregroundStyle(Color.cyan.opacity(bucket.from >= 80 ? 0.95 : 0.65))
                .annotation(position: .top, spacing: 2) {
                    if bucket.count > 0 {
                        Text(bucket.count, format: .number)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
        }
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let label = value.as(String.self) {
                        Text(verbatim: label).foregroundStyle(Color.secondary)
                    }
                }
            }
        }
        .chartXAxisLabel("Percentage points used", alignment: .center)
        .chartYAxis(.hidden)
        .overlay {
            if depth.isEmpty { ChartEmptyText(text: Text("No discharges in this time yet.")) }
        }
        .frame(height: 170)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Discharge depth"))
    }
}

/// The newest charge cycles, each a bar of the discharges it was made of.
struct CycleBars: View {
    let cycles: [DischargeDepth.Cycle]

    private static let tints: [Color] = [.cyan, .blue, .teal, .indigo]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(cycles) { cycle in
                HStack(spacing: 10) {
                    Text(name(cycle))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 80, alignment: .leading)
                    GeometryReader { proxy in
                        HStack(spacing: 1.5) {
                            ForEach(Array(cycle.parts.enumerated()), id: \.offset) { index, part in
                                Self.tints[index % Self.tints.count].opacity(0.75)
                                    .frame(width: max(proxy.size.width * Double(part) / 100 - 1.5, 2))
                            }
                        }
                        .frame(width: proxy.size.width, alignment: .leading)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(.capsule)
                    }
                    .frame(height: 10)
                    Text(cycle.parts.map(String.init).joined(separator: " + "))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 150, alignment: .trailing)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Counted back from the one under way: they're WatchMyBattery's own count of whole batteries used, which needn't
    /// line up with where the battery's controller starts a new cycle.
    private func name(_ cycle: DischargeDepth.Cycle) -> String {
        switch cycle.id {
        case 0: String(localized: "This cycle")
        case 1: String(localized: "Last cycle")
        default: String(localized: "\(cycle.id) cycles ago")
        }
    }
}

/// What a chart says while there's nothing to draw.
struct ChartEmptyText: View {
    let text: Text

    var body: some View {
        text
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 40)
    }
}
