import BatteryKit
import Charts
import SwiftUI

/// What the Mac drew, and what came from the charger, on average in each hour, day or week.
struct PowerChart: View {
    let report: VitalsReport
    let previous: VitalsReport?
    @State private var hovered: Date?

    private static let mac = String(localized: "Mac")
    private static let charger = String(localized: "From Charger")

    var body: some View {
        let unit = report.granularity.calendarComponent
        let periods = report.periods
        let picked = VitalsAxis.index(at: hovered, in: report)
        VStack(alignment: .leading, spacing: 4) {
            HoverCaption(text: caption(picked))
            Chart {
                ForEach(periods.indices, id: \.self) { index in
                    let period = periods[index]
                    if let mac = period.stats.system.mean {
                        BarMark(x: .value("Time", period.start, unit: unit), y: .value("Watts", mac), width: VitalsAxis.barWidth(periods.count))
                            .cornerRadius(2.5)
                            .foregroundStyle(by: .value("Series", Self.mac))
                            .opacity(picked == nil || picked == index ? 1 : 0.35)
                    }
                    if let charger = period.stats.charger.mean {
                        LineMark(x: .value("Time", period.start, unit: unit), y: .value("Watts", charger), series: .value("Line", "charger"))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                            .foregroundStyle(by: .value("Series", Self.charger))
                    }
                    if let before = VitalsAxis.before(previous, at: index)?.stats.system.mean {
                        LineMark(x: .value("Time", period.start, unit: unit), y: .value("Watts", before), series: .value("Line", "before"))
                            .interpolationMethod(.monotone)
                            .lineStyle(VitalsAxis.beforeStyle)
                            .foregroundStyle(by: .value("Series", VitalsAxis.beforeName))
                    }
                }
            }
            .chartForegroundStyleScale(
                domain: previous == nil ? [Self.mac, Self.charger] : [Self.mac, Self.charger, VitalsAxis.beforeName],
                range: previous == nil ? [Color.accentColor.opacity(0.8), .green] : [Color.accentColor.opacity(0.8), .green, .secondary]
            )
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
                        if let watts = value.as(Double.self) {
                            Text(VitalsText.watts(watts))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
            .chartXSelection(value: $hovered)
            .frame(height: 200)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Power"))
            .accessibilityValue(report.whole.stats.system.mean.map { Text("The Mac drew \(VitalsText.watts($0)) on average.") } ?? Text("No readings yet."))
        }
    }

    private func caption(_ index: Int?) -> Text? {
        guard let index else { return nil }
        let period = report.periods[index]
        let name = Text(VitalsAxis.name(of: period, granularity: report.granularity)).foregroundStyle(.primary)
        var parts: [String] = []
        if let mac = period.stats.system.mean { parts.append(String(localized: "Mac \(VitalsText.watts(mac))")) }
        if let charger = period.stats.charger.mean { parts.append(String(localized: "charger \(VitalsText.watts(charger))")) }
        if let charging = period.stats.charging.mean { parts.append(String(localized: "charging \(VitalsText.watts(charging))")) }
        if let before = VitalsAxis.before(previous, at: index)?.stats.system.mean {
            parts.append(String(localized: "before \(VitalsText.watts(before))"))
        }
        return Text("\(name)  \(parts.isEmpty ? String(localized: "no readings") : parts.joined(separator: ", "))")
    }
}

/// The maximum capacity, day by day.
struct HealthChart: View {
    let report: VitalsReport
    @State private var hovered: Date?

    var body: some View {
        let days = report.health.filter { $0.maximumCapacity != nil }
        let picked = hovered.flatMap { date in days.min { abs($0.day.timeIntervalSince(date)) < abs($1.day.timeIntervalSince(date)) } }
        VStack(alignment: .leading, spacing: 4) {
            HoverCaption(text: picked.map(caption))
            Chart {
                ForEach(days) { day in
                    let capacity = (day.maximumCapacity ?? 0) * 100
                    AreaMark(x: .value("Day", day.day, unit: .day), yStart: .value("Bottom", yDomain.lowerBound), yEnd: .value("Capacity", capacity))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(.linearGradient(colors: [.pink.opacity(0.25), .pink.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Day", day.day, unit: .day), y: .value("Capacity", capacity))
                        .interpolationMethod(.stepEnd)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        .foregroundStyle(.pink)
                }
                if let picked, let capacity = picked.maximumCapacity {
                    PointMark(x: .value("Day", picked.day, unit: .day), y: .value("Capacity", capacity * 100))
                        .foregroundStyle(.pink)
                }
            }
            .chartYScale(domain: yDomain)
            .chartXScale(domain: (report.periods.first?.start ?? Date())...(report.periods.last?.end ?? Date()))
            .chartXAxis {
                AxisMarks(values: HistoryAxis.dates(report.periods.map(\.start), granularity: report.granularity)) { _ in
                    AxisValueLabel(format: HistoryAxis.format(count: report.periods.count, granularity: report.granularity))
                        .foregroundStyle(Color.secondary)
                }
            }
            .chartYAxis {
                let ticks = VitalsAxis.ticks(in: yDomain)
                AxisMarks(position: .trailing, values: ticks.values) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let percent = value.as(Double.self) {
                            Text(VitalsText.percent(percent / 100, digits: ticks.digits))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
            .chartXSelection(value: $hovered)
            .overlay {
                if days.isEmpty {
                    Text("The battery's health is read once a day. Its line starts with the first reading.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
            }
            .frame(height: 170)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Maximum capacity"))
        }
    }

    /// A few points around the capacity: it moves by a point or two a year, which a 0–100% scale would hide.
    private var yDomain: ClosedRange<Double> {
        let values = report.health.compactMap(\.maximumCapacity).map { $0 * 100 }
        guard let low = values.min(), let high = values.max() else { return 80...100 }
        return (floor(low) - 3)...max(ceil(high) + 1, 100)
    }

    private func caption(_ day: BatteryVitals.HealthDay) -> Text {
        let name = Text(day.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).foregroundStyle(.primary)
        let capacity = day.maximumCapacity.map { VitalsText.percent($0) } ?? "–"
        if let cycles = day.cycleCount { return Text("\(name)  \(capacity), \(cycles) cycles") }
        return Text("\(name)  \(capacity)")
    }
}
