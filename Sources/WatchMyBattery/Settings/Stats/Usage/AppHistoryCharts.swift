import BatteryKit
import Charts
import SwiftUI

/// An app's use over the report's periods, a bar each, in the app's colour, with the average marked. Bars show how much
/// of the battery it used when this Mac's rate is known (the report's own, ``AppUsageReport/rate``, so they add up to
/// the app's total), energy otherwise. Click a bar to pick its period.
struct AppUsageBars: View {
    let report: AppUsageReport
    let tint: Color
    @Binding var selection: Date?

    var body: some View {
        let periods = report.periods
        let top = periods.map(value).max() ?? 0
        Chart {
            ForEach(periods) { period in
                BarMark(
                    x: .value("Time", period.start, unit: report.granularity.calendarComponent),
                    y: .value("Used", value(period)),
                    width: .ratio(report.granularity == .hour ? 0.7 : 0.58)
                )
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
        .chartYScale(domain: 0...max(top, 0.000_1))
        .chartXAxis {
            AxisMarks(values: HistoryAxis.dates(periods.map(\.start), granularity: report.granularity)) { _ in
                AxisValueLabel(
                    format: HistoryAxis.format(count: periods.count, granularity: report.granularity),
                    centered: report.granularity != .hour && periods.count <= 14
                )
                .foregroundStyle(Color.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(axisLabel(amount))
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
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
        .modifier(PeriodPicking(periods: periods.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }, selection: $selection))
        .frame(height: 140)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(report.app.name), battery used over time"))
        .accessibilityValue(accessibilitySummary)
    }

    /// Over the periods it used anything in.
    private var average: Double? {
        let used = report.periods.map(value).filter { $0 > 0 }
        guard used.count >= 2 else { return nil }
        return used.reduce(0, +) / Double(used.count)
    }

    /// Percentage points of the battery when the rate is known, watt-hours otherwise.
    private func value(_ period: AppUsageReport.Period) -> Double {
        if let rate = report.rate { return period.joules * rate }
        return period.joules / 3600
    }

    private func axisLabel(_ amount: Double) -> String {
        let usesBattery = report.rate != nil
        if amount == 0 { return usesBattery ? "0%" : "0 Wh" }
        if usesBattery { return (amount / 100).formatted(.percent.precision(.significantDigits(1...2))) }
        return amount.formatted(.number.precision(.significantDigits(2))) + " Wh"
    }

    private func color(for period: AppUsageReport.Period) -> Color {
        guard let selection else { return tint }
        return period.start == selection ? tint : tint.opacity(0.25)
    }

    private var accessibilitySummary: String {
        guard let busiest = report.periods.max(by: { $0.joules < $1.joules }), busiest.joules > 0 else {
            return String(localized: "Nothing used yet.")
        }
        let when =
            report.granularity == .hour
            ? busiest.start.formatted(date: .omitted, time: .shortened) : busiest.start.formatted(.dateTime.weekday(.wide).day().month())
        return String(localized: "Used the most at \(when).")
    }
}

/// The app's power draw at each hour of the day, averaged over every day it was measured: when it's busy.
struct AppHourOfDayChart: View {
    let report: AppUsageReport
    let tint: Color

    var body: some View {
        let measured = report.hoursOfDay.filter { $0.watts != nil }
        Chart(measured) { hour in
            RectangleMark(
                xStart: .value("From", Double(hour.hour) + 0.18), xEnd: .value("To", Double(hour.hour) + 0.82),
                yStart: .value("None", 0), yEnd: .value("Watts", hour.watts ?? 0)
            )
            .cornerRadius(2.5)
            .foregroundStyle(report.busiestHour == nil || hour.hour == report.busiestHour ? tint : tint.opacity(0.4))
        }
        .chartXScale(domain: 0...24)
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
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary)
                AxisValueLabel {
                    if let watts = value.as(Double.self) {
                        Text(watts == 0 ? "0 W" : HistoryText.watts(watts))
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
        }
        .frame(height: 140)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Power draw through the day"))
        .accessibilityValue(report.busiestHour.map { Text("Busiest around \(HistoryText.hourOfDay($0)).") } ?? Text("No hour stands out."))
    }
}
