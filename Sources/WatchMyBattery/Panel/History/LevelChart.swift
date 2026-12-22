import BatteryKit
import SwiftUI

/// The battery level over the last 24 hours as a bar every half hour, like
/// iPhone's Battery settings: green while plugged in, red when it ran low.
/// Before history begins there are no bars, so a new history reads as new
/// rather than as one thin line stretched across the day.
///
/// Drawn with plain shapes rather than Swift Charts, which draws with Metal: it's in the panel every time it opens, and
/// took a hundred megabytes of graphics memory for a few seconds then, and again whenever the battery level changed.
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
        HStack(alignment: .top, spacing: 4) {
            VStack(spacing: 0) {
                plot
                Color.clear.frame(height: Self.hoursHeight)
            }
            levelLabels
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

    // MARK: - Layout

    /// Room under the plot for the hours.
    private static let hoursHeight: CGFloat = 17
    private static let hourInterval = 6
    private static let gridStyle = Color.blue.opacity(0.18)

    private var plot: some View {
        ZStack(alignment: .topLeading) {
            LevelLines()
                .stroke(Self.gridStyle, lineWidth: 0.5)
            VerticalLines(positions: hours.map(position))
                .stroke(Self.gridStyle, style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
            // One shape for each colour rather than one for each bar: a few layers to draw instead of 48.
            ForEach(bars) { bars in
                BarShapes(bars: bars.bars).fill(bars.color)
            }
            if !forecast.isEmpty { forecastMarks }
        }
        .overlay(alignment: .bottomLeading) { hourLabels }
    }

    /// 100, 50 and 0 %, each level with its line.
    private var levelLabels: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach([100, 50, 0], id: \.self) { level in
                if level < 100 { Spacer(minLength: 0) }
                Text(Double(level) / 100, format: .percent)
                    .fixedSize()
                    // Centred on the line, whatever its own height.
                    .frame(height: 0)
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .padding(.bottom, Self.hoursHeight)
    }

    /// The hour at each line, to its right, under the plot; left out where it wouldn't fit.
    private var hourLabels: some View {
        GeometryReader { geometry in
            ForEach(hours, id: \.self) { hour in
                let x = position(hour) * geometry.size.width + 4
                ViewThatFits(in: .horizontal) {
                    Text(hour, format: .dateTime.hour())
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
                .frame(width: max(geometry.size.width - x, 0), alignment: .leading)
                .offset(x: x, y: geometry.size.height + 4)
            }
        }
    }

    /// Every sixth hour on the clock, from the one the chart starts in.
    private var hours: [Date] {
        let calendar = Calendar.current
        guard let first = calendar.dateInterval(of: .hour, for: start)?.start else { return [] }
        return (0...4).compactMap { calendar.date(byAdding: .hour, value: $0 * Self.hourInterval, to: first) }.filter { $0 >= start && $0 <= end }
    }

    /// Where a time is across the plot, from 0 to 1.
    private func position(_ date: Date) -> Double {
        date.timeIntervalSince(start) / end.timeIntervalSince(start)
    }

    // MARK: - Marks

    private struct Bars: Identifiable {
        let color: Color
        var bars: [BarShapes.Bar]
        var id: Color { color }
    }

    /// The half hours, by colour: each a bar from empty up to the level, a little narrower than its slot.
    private var bars: [Bars] {
        var groups: [Bars] = []
        for bucket in filled {
            let inset = bucket.end.timeIntervalSince(bucket.start) * Self.gap / 2
            let bar = BarShapes.Bar(
                from: position(bucket.start.addingTimeInterval(inset)), to: position(bucket.end.addingTimeInterval(-inset)),
                height: Double(bucket.percentage ?? 0) / 100)
            let color = color(for: bucket)
            if let index = groups.firstIndex(where: { $0.color == color }) {
                groups[index].bars.append(bar)
            } else {
                groups.append(Bars(color: color, bars: [bar]))
            }
        }
        return groups
    }

    /// The hours ahead: a soft band under a dashed line from now, the way the level should go, and a hairline at now.
    @ViewBuilder private var forecastMarks: some View {
        let points = forecast.map { CGPoint(x: position($0.date), y: $0.percentage / 100) }
        VerticalLines(positions: [position(now)])
            .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
        ForecastShape(points: points, isFilled: true)
            .fill(
                LinearGradient(
                    colors: [forecastColor.opacity(0.22), forecastColor.opacity(0.02)],
                    startPoint: UnitPoint(x: 0.5, y: 1 - (points.map(\.y).max() ?? 1)), endPoint: .bottom))
        ForecastShape(points: points, isFilled: false)
            .stroke(forecastColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3]))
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

// MARK: - Shapes

/// Lines across at full, half and empty.
private nonisolated struct LevelLines: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for y in [rect.minY, rect.midY, rect.maxY] {
                path.move(to: CGPoint(x: rect.minX, y: y))
                path.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
        }
    }
}

/// Lines from top to bottom, at `positions` from 0 to 1.
private nonisolated struct VerticalLines: Shape {
    let positions: [Double]

    func path(in rect: CGRect) -> Path {
        Path { path in
            for position in positions {
                let x = rect.minX + position * rect.width
                path.move(to: CGPoint(x: x, y: rect.minY))
                path.addLine(to: CGPoint(x: x, y: rect.maxY))
            }
        }
    }
}

/// Bars standing on the bottom edge, all in one shape.
private nonisolated struct BarShapes: Shape {
    struct Bar {
        /// Its sides and its height, from 0 to 1.
        let from: Double
        let to: Double
        let height: Double
    }

    let bars: [Bar]

    func path(in rect: CGRect) -> Path {
        Path { path in
            for bar in bars where bar.height > 0 {
                let height = bar.height * rect.height
                path.addRoundedRect(
                    in: CGRect(x: rect.minX + bar.from * rect.width, y: rect.maxY - height, width: (bar.to - bar.from) * rect.width, height: height),
                    cornerSize: CGSize(width: min(1.5, height / 2), height: min(1.5, height / 2)))
            }
        }
    }
}

/// The forecast through its points (from 0 to 1, y from the bottom): its line, or the area under it.
private nonisolated struct ForecastShape: Shape {
    let points: [CGPoint]
    let isFilled: Bool

    func path(in rect: CGRect) -> Path {
        // A point every quarter of an hour or so is a few pixels apart, so straight lines between them look smooth.
        let points = points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.maxY - $0.y * rect.height) }
        guard let first = points.first, let last = points.last else { return Path() }
        return Path { path in
            path.addLines(points)
            guard isFilled else { return }
            path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
            path.addLine(to: CGPoint(x: first.x, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
