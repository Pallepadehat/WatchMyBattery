import BatteryKit
import Charts
import SwiftUI

/// What the pointer is over, or what the chart says, written above it.
struct HoverCaption: View {
    let text: Text?

    var body: some View {
        (text ?? Text(verbatim: " "))
            .font(.callout)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// What the vitals' charts share: their bars, the period before's line, and their y axis.
enum VitalsAxis {
    static let beforeStyle = StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3])
    static let beforeName = String(localized: "Before")

    /// "Mon 14:00", "Mon 12 Nov" or "Week of 11 Nov": a bar's name, for its caption.
    static func name(of period: VitalsReport.Period, granularity: UsageReport.Granularity) -> String {
        name(start: period.start, granularity: granularity)
    }

    /// The name of the hour, day or week starting at `start`.
    static func name(start: Date, granularity: UsageReport.Granularity) -> String {
        switch granularity {
        case .hour: start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        case .day: start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        case .week: String(localized: "Week of \(start.formatted(.dateTime.day().month(.abbreviated)))")
        }
    }

    /// The bar the pointer is over, by its place.
    static func index(at date: Date?, in report: VitalsReport) -> Int? {
        guard let date else { return nil }
        return report.periods.firstIndex { $0.start <= date && date < $0.end }
    }

    static func barWidth(_ count: Int) -> MarkDimension { .ratio(count > 45 ? 0.75 : 0.6) }

    /// The period before's value at the same place: its `index`th hour, day or week.
    static func before(_ previous: VitalsReport?, at index: Int) -> VitalsReport.Period? {
        guard let previous, previous.periods.indices.contains(index) else { return nil }
        return previous.periods[index]
    }

    /// About three round values within `domain` (steps of 1, 2, 2.5 or 5 times a power of ten), and the decimals they
    /// need to read apart.
    static func ticks(in domain: ClosedRange<Double>, count: Int = 3) -> (values: [Double], digits: Int) {
        let span = domain.upperBound - domain.lowerBound
        guard span > 0, span.isFinite else { return ([domain.lowerBound], 0) }
        let raw = span / Double(count)
        let magnitude = pow(10, floor(log10(raw)))
        let step = [1, 2, 2.5, 5, 10].map { $0 * magnitude }.first { $0 >= raw } ?? 10 * magnitude
        let first = (domain.lowerBound / step).rounded(.up) * step
        let values = stride(from: first, through: domain.upperBound + step * 0.001, by: step).map { ($0 / step).rounded() * step }
        var digits = 0
        while digits < 4, abs((step * pow(10, Double(digits))).rounded() - step * pow(10, Double(digits))) > 1e-6 { digits += 1 }
        return (values, digits)
    }

    /// The y axis's room around some readings, so a steady line isn't drawn as a flat bar at the very top.
    static func paddedDomain(_ values: [Double], including threshold: Double?) -> ClosedRange<Double> {
        var values = values
        if let threshold { values.append(threshold) }
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let pad = max((high - low) * 0.12, abs(high) * 0.01, 0.1)
        return (low - pad)...(high + pad)
    }
}

/// A bar from the lowest to the highest reading in each hour, day or week, with a tick at the average, and the period
/// before's averages as a dashed line when comparing.
struct VitalsRangeChart: View {
    let report: VitalsReport
    let previous: VitalsReport?
    let stats: KeyPath<VitalsStats, ReadingStats>
    let tint: Color
    /// From what's recorded to what's shown (°C to °F, say).
    let convert: (Double) -> Double
    /// A shown value, as text, with at least this many decimals.
    let format: (Double, Int) -> String
    var threshold: Double?
    var domain: ClosedRange<Double>?
    var height: CGFloat = 130

    @State private var hovered: Date?

    var body: some View {
        let unit = report.granularity.calendarComponent
        let periods = report.periods
        let picked = VitalsAxis.index(at: hovered, in: report)
        let isEmpty = report.whole.stats[keyPath: stats].isEmpty
        VStack(alignment: .leading, spacing: 4) {
            HoverCaption(text: caption(picked))
            Chart {
                ForEach(periods.indices, id: \.self) { index in
                    let period = periods[index]
                    let values = period.stats[keyPath: stats]
                    if let low = values.low.map(convert), let high = values.high.map(convert) {
                        let isPicked = picked == nil || picked == index
                        BarMark(
                            x: .value("Time", period.start, unit: unit), yStart: .value("Lowest", low),
                            yEnd: .value("Highest", max(high, low + span * 0.012)), width: VitalsAxis.barWidth(periods.count)
                        )
                        .cornerRadius(2.5)
                        .foregroundStyle(tint.opacity(isPicked ? 0.75 : 0.25))
                        if let mean = values.mean {
                            RectangleMark(
                                x: .value("Time", period.start, unit: unit), y: .value("Average", convert(mean)),
                                width: VitalsAxis.barWidth(periods.count), height: .fixed(2)
                            )
                            .foregroundStyle(Color.primary.opacity(isPicked ? 0.7 : 0.25))
                        }
                    }
                    if let mean = VitalsAxis.before(previous, at: index)?.stats[keyPath: stats].mean {
                        LineMark(x: .value("Time", period.start, unit: unit), y: .value("Before", convert(mean)), series: .value("Series", "before"))
                            .interpolationMethod(.monotone)
                            .lineStyle(VitalsAxis.beforeStyle)
                            .foregroundStyle(Color.secondary)
                    }
                }
                if let threshold {
                    RuleMark(y: .value("Warm", threshold))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(.orange.opacity(0.7))
                }
            }
            .chartXScale(domain: (periods.first?.start ?? Date())...(periods.last?.end ?? Date()))
            .chartYScale(domain: yDomain)
            .chartXAxis {
                AxisMarks(values: HistoryAxis.dates(periods.map(\.start), granularity: report.granularity)) { _ in
                    AxisValueLabel(format: HistoryAxis.format(count: periods.count, granularity: report.granularity))
                        .foregroundStyle(Color.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: ticks.values) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(format(number, ticks.digits))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
            .chartXSelection(value: $hovered)
            .overlay {
                if isEmpty {
                    Text("No readings in this time yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: height)
            .accessibilityElement(children: .ignore)
            .accessibilityValue(accessibilityValue)
        }
    }

    private var yDomain: ClosedRange<Double> {
        if let domain { return domain }
        let mine = report.whole.stats[keyPath: stats]
        let theirs = previous?.whole.stats[keyPath: stats]
        let values = [mine.low, mine.high, theirs?.mean].compactMap { $0.map(convert) }
        return VitalsAxis.paddedDomain(values, including: threshold)
    }

    private var span: Double { yDomain.upperBound - yDomain.lowerBound }

    /// Round steps for the axis, and the decimals they need, which captions use too, so nothing reads as two of the same.
    private var ticks: (values: [Double], digits: Int) { VitalsAxis.ticks(in: yDomain) }

    private func caption(_ index: Int?) -> Text? {
        guard let index else { return nil }
        let period = report.periods[index]
        let values = period.stats[keyPath: stats]
        let name = Text(VitalsAxis.name(of: period, granularity: report.granularity)).foregroundStyle(.primary)
        let before =
            VitalsAxis.before(previous, at: index)?.stats[keyPath: stats].mean.map { String(localized: ", before \(format(convert($0), ticks.digits))") } ?? ""
        guard let low = values.low, let high = values.high, let mean = values.mean else { return Text("\(name)  no readings") }
        return Text(
            "\(name)  \(format(convert(low), ticks.digits))–\(format(convert(high), ticks.digits)), avg \(format(convert(mean), ticks.digits))\(before)")
    }

    private var accessibilityValue: String {
        let whole = report.whole.stats[keyPath: stats]
        guard let low = whole.low, let high = whole.high else { return String(localized: "No readings yet.") }
        return String(localized: "From \(format(convert(low), ticks.digits)) to \(format(convert(high), ticks.digits)).")
    }
}

/// Each hour of the day over the whole period: the range of readings in it, and their average. When in the day the
/// battery runs warm, or the Mac draws the most.
struct VitalsHourOfDayChart: View {
    let report: VitalsReport
    let previous: VitalsReport?
    let stats: KeyPath<VitalsStats, ReadingStats>
    let tint: Color
    let convert: (Double) -> Double
    /// A shown value, as text, with at least this many decimals.
    let format: (Double, Int) -> String
    var threshold: Double?
    /// What the chart says, when the pointer isn't on it.
    var summary: Text?

    @State private var hovered: Double?

    var body: some View {
        let hours = report.hoursOfDay
        let picked = hovered.map { min(max(Int($0), 0), 23) }
        VStack(alignment: .leading, spacing: 4) {
            HoverCaption(text: picked.map(caption) ?? summary)
            Chart {
                ForEach(hours) { hour in
                    let values = hour.stats[keyPath: stats]
                    let x = Double(hour.hour)
                    if let low = values.low.map(convert), let high = values.high.map(convert) {
                        let isPicked = picked == nil || picked == hour.hour
                        RectangleMark(
                            xStart: .value("From", x + 0.18), xEnd: .value("To", x + 0.82), yStart: .value("Lowest", low),
                            yEnd: .value("Highest", max(high, low + span * 0.012))
                        )
                        .cornerRadius(2.5)
                        .foregroundStyle(tint.opacity(isPicked ? 0.75 : 0.25))
                        if let mean = values.mean {
                            RectangleMark(
                                xStart: .value("From", x + 0.18), xEnd: .value("To", x + 0.82), y: .value("Average", convert(mean)), height: .fixed(2)
                            )
                            .foregroundStyle(Color.primary.opacity(isPicked ? 0.7 : 0.25))
                        }
                    }
                }
                if let previous {
                    ForEach(previous.hoursOfDay) { hour in
                        if let mean = hour.stats[keyPath: stats].mean {
                            LineMark(x: .value("Hour", Double(hour.hour) + 0.5), y: .value("Before", convert(mean)), series: .value("Series", "before"))
                                .interpolationMethod(.monotone)
                                .lineStyle(VitalsAxis.beforeStyle)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
                if let threshold {
                    RuleMark(y: .value("Warm", threshold))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(.orange.opacity(0.7))
                }
            }
            .chartXScale(domain: 0...24)
            .chartYScale(domain: yDomain)
            .chartXAxis {
                AxisMarks(values: [0.0, 6, 12, 18, 24]) { value in
                    AxisValueLabel {
                        if let hour = value.as(Double.self) {
                            Text(HistoryText.hourLabel(Int(hour) % 24))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: ticks.values) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(format(number, ticks.digits))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
            .chartXSelection(value: $hovered)
            .overlay {
                if report.whole.stats[keyPath: stats].isEmpty {
                    Text("No readings in this time yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 190)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Through the day"))
            .accessibilityValue(summary ?? Text(verbatim: ""))
        }
    }

    private var yDomain: ClosedRange<Double> {
        let mine = report.hoursOfDay.flatMap { [$0.stats[keyPath: stats].low, $0.stats[keyPath: stats].high] }
        let theirs = previous?.hoursOfDay.map { $0.stats[keyPath: stats].mean } ?? []
        return VitalsAxis.paddedDomain((mine + theirs).compactMap { $0.map(convert) }, including: threshold)
    }

    private var span: Double { yDomain.upperBound - yDomain.lowerBound }

    /// Round steps for the axis, and the decimals they need, which captions use too, so nothing reads as two of the same.
    private var ticks: (values: [Double], digits: Int) { VitalsAxis.ticks(in: yDomain) }

    private func caption(_ hour: Int) -> Text {
        let values = report.hoursOfDay[hour].stats[keyPath: stats]
        let name = Text(HistoryText.hourOfDay(hour)).foregroundStyle(.primary)
        let before =
            previous.flatMap { $0.hoursOfDay[hour].stats[keyPath: stats].mean }.map { String(localized: ", before \(format(convert($0), ticks.digits))") } ?? ""
        guard let low = values.low, let high = values.high, let mean = values.mean else { return Text("\(name)  no readings") }
        return Text(
            "\(name)  \(format(convert(low), ticks.digits))–\(format(convert(high), ticks.digits)), avg \(format(convert(mean), ticks.digits))\(before)")
    }
}
