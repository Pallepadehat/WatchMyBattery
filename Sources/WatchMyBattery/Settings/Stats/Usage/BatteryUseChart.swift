import BatteryKit
import Charts
import SwiftUI

/// How much battery each day (or week) used, with the average marked. Click a bar for its apps.
struct BatteryUseChart: View {
    let report: UsageReport
    @Binding var selection: Date?

    var body: some View {
        let periods = report.periods
        Chart {
            ForEach(periods) { period in
                BarMark(x: .value("Time", period.start, unit: unit), y: .value("Used", period.drained), width: HistoryAxis.barWidth(count: periods.count))
                    .cornerRadius(3)
                    .foregroundStyle(color(for: period))
            }
            // Always there, faded while a bar is picked: taking it (and its label) away would resize the plot and
            // shift every bar sideways.
            if let average {
                RuleMark(y: .value("Average", average))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(.secondary.opacity(selection == nil ? 1 : 0.35))
            }
        }
        .chartYScale(domain: 0...scale.top)
        .chartXAxis {
            AxisMarks(values: HistoryAxis.dates(periods.map(\.start), granularity: report.granularity)) { _ in
                AxisValueLabel(
                    format: HistoryAxis.format(count: periods.count, granularity: report.granularity), centered: periods.count <= 14
                )
                .foregroundStyle(Color.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: scale.marks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                AxisValueLabel {
                    if let level = value.as(Int.self) {
                        Text(HistoryText.points(Double(level)))
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
            // The average's line is named where the axis is, like Screen Time's, rather than over the bars.
            if let average {
                AxisMarks(position: .leading, values: [average]) { _ in
                    AxisValueLabel {
                        Text("avg")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
        }
        .overlay {
            if report.isEmpty {
                Text("Each day's battery use shows here, from the first time the Mac runs on battery.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
        }
        .modifier(PeriodPicking(periods: periods.map(\.interval), selection: $selection))
        .frame(height: 150)
        .help(report.granularity == .week ? "Click a week for its apps." : "Click a day for its apps.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(report.granularity == .week ? Text("Battery used each week") : Text("Battery used each day"))
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Adjust to pick a day and see its apps.")
    }

    /// 0, 50 and 100% for days; for weeks, which use several charges each, a step that keeps three labels apart
    /// (0, 300, 600%), with the top on a step.
    private var scale: (top: Int, marks: [Int]) {
        let most = report.periods.map(\.drained).max() ?? 0
        guard most > 100 else { return (100, [0, 50, 100]) }
        let step = [100, 200, 250, 500, 1000, 2000].first { $0 * 2 >= most } ?? 5000
        let top = Int((Double(most) / Double(step)).rounded(.up)) * step
        return (top, Array(stride(from: 0, through: top, by: step)))
    }

    /// Over the days (or weeks) that used any.
    private var average: Double? {
        let used = report.periods.map(\.drained).filter { $0 > 0 }
        guard used.count >= 2 else { return nil }
        return Double(used.reduce(0, +)) / Double(used.count)
    }

    private var unit: Calendar.Component { report.granularity == .week ? .weekOfYear : .day }

    private func color(for period: UsageReport.Period) -> Color {
        guard let selection else { return Color.accentColor }
        return period.start == selection ? Color.accentColor : Color.accentColor.opacity(0.25)
    }

    private var accessibilityValue: String {
        guard let most = report.periods.max(by: { $0.drained < $1.drained }), most.drained > 0 else { return "" }
        let name = most.start.formatted(.dateTime.weekday(.wide).day().month())
        return String(
            localized: "\(HistoryText.points(Double(report.drained))) in all, the most \(HistoryText.points(Double(most.drained))) on \(name).")
    }
}
