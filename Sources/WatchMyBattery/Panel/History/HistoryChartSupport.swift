import BatteryKit
import Charts
import SwiftUI

/// Clicking a bar picks its period, and clicking it again lets go; the arrow keys step through them for VoiceOver.
struct PeriodPicking: ViewModifier {
    let periods: [DateInterval]
    @Binding var selection: Date?

    func body(content: Content) -> some View {
        if periods.isEmpty {
            content
        } else {
            content
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle()
                            .fill(.clear)
                            .contentShape(.rect)
                            .onTapGesture { location in
                                guard let frame = proxy.plotFrame else { return }
                                let x = location.x - geometry[frame].origin.x
                                guard let date: Date = proxy.value(atX: x),
                                    let period = periods.first(where: { $0.start <= date && date < $0.end })
                                else { return }
                                withAnimation(.snappy(duration: 0.25)) {
                                    selection = selection == period.start ? nil : period.start
                                }
                            }
                    }
                }
                .accessibilityAdjustableAction { direction in
                    let index = periods.firstIndex { $0.start == selection }
                    switch direction {
                    case .increment: selection = periods[min((index ?? -1) + 1, periods.count - 1)].start
                    case .decrement: selection = index.map { $0 > 0 ? periods[$0 - 1].start : nil } ?? nil
                    @unknown default: break
                    }
                }
        }
    }
}

/// Where the date labels go on the history's charts: every day for a week or two, then every week or two, or the
/// first week of each month over a year, so they never crowd.
enum HistoryAxis {
    static func dates(_ starts: [Date], granularity: UsageReport.Granularity) -> [Date] {
        switch granularity {
        case .hour: return starts.filter { Calendar.current.component(.hour, from: $0) % 6 == 0 }
        case .week: return starts.filter { Calendar.current.component(.day, from: $0) <= 7 }
        case .day:
            guard starts.count > 14 else { return starts }
            let step = starts.count > 45 ? 14 : 7
            return starts.enumerated().filter { (starts.count - 1 - $0.offset) % step == 0 }.map(\.element)
        }
    }

    static func format(count: Int, granularity: UsageReport.Granularity) -> Date.FormatStyle {
        switch granularity {
        case .hour: .dateTime.hour()
        case .week: .dateTime.month(.abbreviated)
        case .day: count > 14 ? .dateTime.day().month(.abbreviated) : .dateTime.weekday(.abbreviated)
        }
    }

    /// A bar's width in its slot: a little wider when there are many, so they don't thin to hairlines.
    static func barWidth(count: Int) -> MarkDimension { .ratio(count > 45 ? 0.72 : 0.58) }
}

extension UsageReport.Granularity {
    /// The calendar unit each of a chart's bars spans.
    var calendarComponent: Calendar.Component {
        switch self {
        case .hour: .hour
        case .day: .day
        case .week: .weekOfYear
        }
    }
}
