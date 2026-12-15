import BatteryKit
import Charts
import SwiftUI

/// The kinds of time a ``ChargeTime`` tells apart, each with its colour.
enum ChargeKind: CaseIterable, Identifiable {
    case onBattery, charging, holding, full

    var id: Self { self }

    var title: String {
        switch self {
        case .onBattery: String(localized: "On Battery")
        case .charging: String(localized: "Charging")
        case .holding: String(localized: "Held at Limit")
        case .full: String(localized: "Sitting Full")
        }
    }

    var color: Color {
        switch self {
        case .onBattery: .blue
        case .charging: .green
        case .holding: .teal
        case .full: .orange
        }
    }

    var help: String {
        switch self {
        case .onBattery: String(localized: "Awake and running on the battery.")
        case .charging: String(localized: "On the charger, with the battery charging.")
        case .holding: String(localized: "On the charger, with the battery held below full by a charge limit or Optimized Battery Charging.")
        case .full: String(localized: "On the charger with the battery full, where a battery wears fastest.")
        }
    }

    func seconds(_ time: ChargeTime) -> Double {
        switch self {
        case .onBattery: time.onBattery
        case .charging: time.charging
        case .holding: time.holding
        case .full: time.full
        }
    }
}

/// The period's time as one bar, split by what the battery was doing, with what each part was.
struct ChargeSplit: View {
    let time: ChargeTime

    /// The hairline between the bar's parts.
    private static let gap: CGFloat = 2

    var body: some View {
        let total = max(time.total, 1)
        VStack(alignment: .leading, spacing: 12) {
            bar(total: total)
            HStack(alignment: .top, spacing: 0) {
                ForEach(ChargeKind.allCases) { kind in
                    legend(kind, total: total)
                }
            }
        }
    }

    private func bar(total: Double) -> some View {
        let kinds = ChargeKind.allCases.filter { $0.seconds(time) > 0 }
        return GeometryReader { proxy in
            HStack(spacing: Self.gap) {
                ForEach(kinds) { kind in
                    Rectangle()
                        .fill(kind.color.gradient)
                        .frame(width: max((proxy.size.width - Double(kinds.count - 1) * Self.gap) * kind.seconds(time) / total, 3))
                        .help(Text("\(kind.title): \(HistoryText.duration(kind.seconds(time)))"))
                }
            }
            .clipShape(.rect(cornerRadius: 5, style: .continuous))
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    /// A kind's name, its time and its share, under the bar.
    private func legend(_ kind: ChargeKind, total: Double) -> some View {
        let seconds = kind.seconds(time)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle()
                    .fill(kind.color)
                    .frame(width: 7, height: 7)
                Text(kind.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(HistoryText.duration(seconds))
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(seconds > 0 ? .primary : .tertiary)
                .contentTransition(.numericText())
            Text(seconds > 0 ? HistoryText.share(seconds / total) : " ")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(kind.help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title)
        .accessibilityValue(DurationText.spoken(seconds))
    }
}

/// Each day (or hour, or week) on the charger, stacked: charging, held at the limit, sitting full.
struct ChargeTimeChart: View {
    let report: VitalsReport

    private static let kinds: [ChargeKind] = [.charging, .holding, .full]

    var body: some View {
        let periods = report.periods
        Chart {
            ForEach(periods) { period in
                ForEach(Self.kinds) { kind in
                    let hours = kind.seconds(period.charge) / 3600
                    if hours > 0 {
                        BarMark(
                            x: .value("Time", period.start, unit: report.granularity.calendarComponent), y: .value("Hours", hours),
                            width: HistoryAxis.barWidth(count: periods.count)
                        )
                        .foregroundStyle(by: .value("Kind", kind.title))
                    }
                }
            }
        }
        .chartForegroundStyleScale(domain: Self.kinds.map(\.title), range: Self.kinds.map(\.color))
        .chartLegend(.hidden)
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
                    if let hours = value.as(Double.self) {
                        Text(hours == 0 ? "0" : HistoryText.duration(hours * 3600))
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
        }
        .frame(height: 140)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Time on the charger"))
        .accessibilityValue(Text("\(HistoryText.duration(report.whole.charge.pluggedIn)) in all."))
    }
}
