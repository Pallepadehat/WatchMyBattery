import BatteryKit
import Charts
import SwiftUI

/// How much battery each of the last ten days used, a bar a day, like iPhone's Battery settings. A day can use more
/// than 100% when the Mac was charged in between. Click a day to see its own apps.
struct DayChart: View {
    let days: [UsageProfile.Day]
    let usesColor: Bool
    @Binding var selection: Date?

    var body: some View {
        let top = max(100, days.map(\.drained).max() ?? 0)
        Chart(days) { day in
            BarMark(x: .value("Day", day.start, unit: .day), y: .value("Used", day.drained), width: .ratio(0.62))
                .cornerRadius(1.5)
                .foregroundStyle(color(for: day))
        }
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: days.map(\.start)) { value in
                AxisValueLabel(centered: true) {
                    if let date = value.as(Date.self) {
                        Text(date, format: .dateTime.weekday(.narrow))
                            .font(.system(size: 10, weight: date == selection ? .bold : .regular))
                            .foregroundStyle(date == selection ? Color.primary : Color.secondary)
                    }
                }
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
            if days.allSatisfy({ $0.drained == 0 }) {
                Text("Each day's battery use shows here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .modifier(PeriodPicking(periods: intervals, selection: $selection))
        .frame(height: 128)
        .help("Click a day to see the apps that used the most battery that day.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery used each day, last 10 days")
        .accessibilityValue(accessibilitySummary)
        .accessibilityHint("Adjust to pick a day and see its apps.")
    }

    private var intervals: [DateInterval] {
        days.map { day in
            DateInterval(start: day.start, end: Calendar.current.date(byAdding: .day, value: 1, to: day.start) ?? day.start.addingTimeInterval(24 * 3600))
        }
    }

    /// The picked day stands out; the others step back.
    private func color(for day: UsageProfile.Day) -> Color {
        let plain = LevelChart.plainBar
        guard let selection else { return plain }
        guard day.start == selection else { return plain.opacity(0.4) }
        return usesColor ? Color.accentColor : Color.primary.opacity(0.75)
    }

    private var accessibilitySummary: String {
        let format = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))
        if let day = days.first(where: { $0.start == selection }) {
            return "\(day.start.formatted(.dateTime.weekday(.wide))) \((Double(day.drained) / 100).formatted(format))"
        }
        return days.filter { $0.drained > 0 }
            .map { "\($0.start.formatted(.dateTime.weekday(.wide))) \((Double($0.drained) / 100).formatted(format))" }
            .joined(separator: ", ")
    }
}
