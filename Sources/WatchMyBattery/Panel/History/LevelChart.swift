import BatteryKit
import Charts
import SwiftUI

/// The battery level over the last 24 hours as a bar every half hour, like
/// iPhone's Battery settings: green while plugged in, red when it ran low.
/// Before history begins there are no bars, so a new history reads as new
/// rather than as one thin line stretched across the day.
struct LevelChart: View {
    /// Time on battery: a quiet grey, so the green of time plugged in, and the red of running low, stand out.
    static let plainBar = Color.secondary.opacity(0.55)
    private static let red = Color(red: 0.95, green: 0.27, blue: 0.23)
    /// Room between bars, as a share of each slot.
    private static let gap = 0.28
    /// With a forecast, the chart's last quarter is the hours ahead: 18 hours back, 6 ahead.
    private static let forecastSpan: TimeInterval = 6 * 3600

    /// Only the slices with a level: before history begins there's nothing to draw.
    let filled: [BatteryHistory.LevelBucket]
    let start: Date
    let end: Date
    let now: Date
    let current: BatterySnapshot
    let usesColor: Bool
    /// Where the level is headed, up to the chart's end.
    let forecast: [BatteryForecast.Point]

    init(
        buckets: [BatteryHistory.LevelBucket], start: Date, now: Date, current: BatterySnapshot, usesColor: Bool, forecast: BatteryForecast?
    ) {
        let shift = forecast == nil ? 0 : Self.forecastSpan
        let start = start.addingTimeInterval(shift)
        let end = now.addingTimeInterval(shift)
        filled = buckets.filter { $0.percentage != nil && $0.start >= start }
        self.start = start
        self.end = end
        self.now = now
        self.current = current
        self.usesColor = usesColor
        self.forecast = forecast.map { Self.clip($0.points, to: end) } ?? []
    }

    var body: some View {
        Chart {
            ForEach(filled) { bucket in
                bar(bucket)
            }
            if !forecast.isEmpty {
                forecastMarks
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2])).foregroundStyle(.quaternary)
                AxisValueLabel(format: .dateTime.hour(), collisionResolution: .greedy)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 50, 100]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                AxisValueLabel {
                    if let level = value.as(Int.self) {
                        Text(Double(level) / 100, format: .percent)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
        }
        .overlay {
            if filled.isEmpty {
                Text("The battery level shows here as it changes.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        // About iPhone's proportions across the panel's width, so the bars read at a glance.
        .frame(height: 128)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(forecast.isEmpty ? "Battery level, last 24 hours" : "Battery level, and where it's headed")
        .accessibilityValue(accessibilitySummary)
    }

    // MARK: - Marks

    /// One half hour: a bar from empty up to the level, a little narrower than its slot.
    private func bar(_ bucket: BatteryHistory.LevelBucket) -> some ChartContent {
        let inset: TimeInterval = bucket.end.timeIntervalSince(bucket.start) * Self.gap / 2
        let from: Date = bucket.start.addingTimeInterval(inset)
        let to: Date = bucket.end.addingTimeInterval(-inset)
        let level: Int = bucket.percentage ?? 0
        return RectangleMark(xStart: .value("Start", from), xEnd: .value("End", to), yStart: .value("Empty", 0), yEnd: .value("Level", level))
            .cornerRadius(1.5)
            .foregroundStyle(color(for: bucket))
    }

    /// The hours ahead: a soft band under a dashed line from now, the way the level should go, and a hairline at now.
    @ChartContentBuilder private var forecastMarks: some ChartContent {
        RuleMark(x: .value("Now", now))
            .lineStyle(StrokeStyle(lineWidth: 1))
            .foregroundStyle(Color.secondary.opacity(0.35))
        ForEach(forecast) { point in
            AreaMark(x: .value("Time", point.date), y: .value("Expected", point.percentage), series: .value("Series", "forecast"))
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(colors: [forecastColor.opacity(0.22), forecastColor.opacity(0.02)], startPoint: .top, endPoint: .bottom))
        }
        ForEach(forecast) { point in
            LineMark(x: .value("Time", point.date), y: .value("Expected", point.percentage), series: .value("Series", "forecast line"))
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3]))
                .foregroundStyle(forecastColor)
        }
    }

    // MARK: - Colours

    private func color(for bucket: BatteryHistory.LevelBucket) -> Color {
        let plain = Self.plainBar
        guard usesColor else { return bucket.isPluggedIn ? plain.opacity(0.45) : plain }
        if bucket.isPluggedIn { return ChargeTrack.green }
        if let level = bucket.percentage, level <= BatteryIcon.lowPercentage { return Self.red }
        return plain
    }

    /// The bars' grey, or red when the line ends up low.
    private var forecastColor: Color {
        guard usesColor, let last = forecast.last, last.percentage <= Double(BatteryIcon.lowPercentage) else { return .secondary }
        return Self.red
    }

    // MARK: - Helpers

    /// The points up to `end`, with one at `end` itself between the two either side, so the line stops at the edge.
    private static func clip(_ points: [BatteryForecast.Point], to end: Date) -> [BatteryForecast.Point] {
        guard let after = points.firstIndex(where: { $0.date > end }) else { return points }
        guard after > 0 else { return [] }
        let a = points[after - 1]
        let b = points[after]
        let share = end.timeIntervalSince(a.date) / b.date.timeIntervalSince(a.date)
        return Array(points[..<after]) + [BatteryForecast.Point(date: end, percentage: a.percentage + (b.percentage - a.percentage) * share)]
    }

    private var accessibilitySummary: String {
        let levels = filled.compactMap(\.percentage)
        guard let lowest = levels.min(), let highest = levels.max() else { return "" }
        let format = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))
        return String(
            localized:
                "Between \((Double(lowest) / 100).formatted(format)) and \((Double(highest) / 100).formatted(format)), now \(current.level.formatted(format))."
        )
    }
}
