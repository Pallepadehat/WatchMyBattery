import BatteryKit
import SwiftUI

/// Settings › Stats › Health: the battery's vital signs right now, and their history. Laid out like System Settings:
/// a short list, a row for each sign (temperature, charge level, power, voltage, health) with a line about it and a
/// sparkline, and a page of its own behind each row, with its chart, its numbers and what to show.
///
/// Each chart is a bar per hour, day or week spanning the lowest and highest reading, with a tick at the average:
/// the range says more about a battery than an average alone. Hover over one for its numbers. The readings can be
/// narrowed to those on battery or plugged in, compared with the period before (a dashed line in each chart, and the
/// change beside each number), and temperature and power seen through the day: each hour of the day, over the period.
/// Reports are worked out once, when something they depend on changes, never while drawing.
struct VitalsPane: View {
    /// A chart over the period, or through the day.
    enum ChartMode: Hashable {
        case overTime
        case throughTheDay
    }

    let model: AppModel

    @AppStorage("vitalsPeriodDays") private var days = 7
    @AppStorage("vitalsFilter") private var filter = VitalsFilter.all
    @AppStorage("vitalsCompares") private var compares = false
    @State private var page: VitalsPage?
    @State private var temperatureMode = ChartMode.overTime
    @State private var powerMode = ChartMode.overTime
    @State private var reports: VitalsReports?
    @State private var now = Date()

    /// `page` opens one of the pages, and `throughTheDay` shows temperature and power through the day, for previews.
    init(model: AppModel, page: VitalsPage? = nil, throughTheDay: Bool = false) {
        self.model = model
        _page = State(initialValue: page)
        _temperatureMode = State(initialValue: throughTheDay ? .throughTheDay : .overTime)
        _powerMode = State(initialValue: throughTheDay ? .throughTheDay : .overTime)
    }

    var body: some View {
        ZStack {
            if let page {
                VitalsDetail(
                    model: model, page: page, reports: reports, periodPicker: periodPicker, chartMode: page == .power ? $powerMode : $temperatureMode,
                    filter: $filter, compares: $compares
                ) {
                    show(nil)
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                VitalsOverview(model: model, reports: reports, periodPicker: periodPicker) { show($0) }
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .task(
            id: ReportKey(
                days: shownDays, filter: filter, compares: compares, revision: model.history.vitalsRevision,
                longevityRevision: model.history.longevity.revision, hour: hour)
        ) {
            let period = VitalsPeriod(days: shownDays)
            let vitals = model.history.vitals
            let start = period.start(endingAt: now)
            let current = vitals.report(from: start, to: now, granularity: period.granularity, filter: filter)
            var previous: VitalsReport?
            if compares {
                let before = period.start(before: start)
                previous = vitals.report(from: before, to: start, granularity: period.granularity, filter: filter)
            }
            let longevity = LongevityReports(
                log: model.history.longevity.log, vitals: vitals, pack: BatteryPackReader.read(), from: start, to: now, granularity: period.granularity)
            reports = VitalsReports(current: current, previous: previous, longevity: longevity, start: start, end: now)
        }
        .task {
            // The readings the panel shows, while this pane is open, and the clock for the charts' last bar.
            while !Task.isCancelled {
                model.battery.refreshReadings()
                model.battery.refreshHealthIfNeeded()
                now = Date()
                try? await Task.sleep(for: .seconds(5), tolerance: .seconds(1))
            }
        }
    }

    private struct ReportKey: Equatable {
        let days: Int
        let filter: VitalsFilter
        let compares: Bool
        let revision: Int
        let longevityRevision: Int
        let hour: Date?
    }

    private var hour: Date? { Calendar.current.dateInterval(of: .hour, for: now)?.start }

    /// The chosen period, or the longest the history keeps.
    private var shownDays: Int {
        let available = VitalsPeriod.available(keeping: model.settings.historyRetention)
        return available.contains { $0.days == days } ? days : available.last?.days ?? 7
    }

    private var periodPicker: VitalsPeriodPicker {
        VitalsPeriodPicker(days: $days, shownDays: shownDays, retention: model.settings.historyRetention)
    }

    private func show(_ page: VitalsPage?) {
        withAnimation(.smooth(duration: 0.35)) { self.page = page }
    }
}

/// The period's readings, and when comparing, the same length of time just before; and the longevity pages' reports
/// for the same period.
struct VitalsReports {
    let current: VitalsReport
    let previous: VitalsReport?
    var longevity: LongevityReports?
    /// The period's ends, for the longevity pages' charts.
    var start = Date.distantPast
    var end = Date()
}
