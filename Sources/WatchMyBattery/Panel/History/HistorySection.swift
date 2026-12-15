import BatteryKit
import SwiftUI

/// The battery's history. Over the last 24 hours: the level with the time
/// plugged in marked, how long it's been on battery since it was unplugged,
/// and the apps that used the most of it. Over the last 10 days, like
/// iPhone's: how much battery each day used, an average day, and the apps;
/// click a day for its own. Click an app for a closer look, and Settings ›
/// Stats has the rest.
struct HistorySection: View {
    /// What the section opens with: nothing picked, except in the preview renderer's pictures of it.
    @MainActor static var previewState: (day: Date?, app: String?) = (nil, nil)

    /// The recorder rather than its history, so the history is only read (and the panel only redrawn when it
    /// changes) while the section is open.
    let recorder: HistoryRecorder
    let snapshot: BatterySnapshot
    let usesColor: Bool
    /// The panel is on screen. It's only hidden when closed, so the clock below has to know to stop.
    let isVisible: Bool
    @Binding var isExpanded: Bool
    @Binding var range: HistoryRange
    /// Where the battery is headed, for the level chart to go on past now; `nil` to stop at now.
    var forecast: BatteryForecast?
    /// Opens Settings › Stats › Usage, at an app's own history when its key is given.
    let openHistory: (String?) -> Void

    /// A minute is plenty: nothing here changes faster.
    @State private var now = Date()
    /// A day picked in the ten-day chart, by its start: its numbers and apps instead of the ten days'.
    @State private var selectedDay: Date? = Self.previewState.day
    /// The app whose row is open, by its key.
    @State private var openApp: String? = Self.previewState.app
    @State private var showsMoreApps = false

    private var start: Date { now.addingTimeInterval(-BatteryHistory.retention) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DisclosureRow(title: range == .day ? "Last 24 Hours" : "Last 10 Days", isExpanded: $isExpanded)

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Period", selection: $range.animation(.snappy(duration: 0.25))) {
                        ForEach(HistoryRange.allCases) { range in
                            Text(range.title).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)

                    switch range {
                    case .day: lastDay
                    case .tenDays: lastTenDays
                    }

                    HStack {
                        Spacer()
                        Button("All History…") { openHistory(nil) }
                            .buttonStyle(.link)
                            .font(.system(size: 11, weight: .medium))
                            .help("Every app, day by day, for as long as the history is kept, in Settings.")
                    }
                }
                .padding(.top, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onChange(of: range) {
            selectedDay = nil
            openApp = nil
        }
        .onChange(of: selectedDay) { openApp = nil }
        .task(id: isExpanded && isVisible) {
            guard isExpanded, isVisible else { return }
            while !Task.isCancelled {
                now = Date()
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
            }
        }
    }
}

// MARK: - The two ranges

extension HistorySection {
    @ViewBuilder private var lastDay: some View {
        let history = recorder.history
        LevelChart(
            buckets: history.levelBuckets(endingAt: now, current: snapshot), start: start, now: now, current: snapshot,
            usesColor: usesColor, forecast: forecast)

        if let stretch = history.sinceUnplugged(snapshot, now: now) {
            SinceUnpluggedRow(stretch: stretch)
        }
        if let forecast, forecast.reachesLow != nil || forecast.runsOut != nil {
            ForecastRow(forecast: forecast)
        }

        appList(title: "Used the most battery", ledger: recorder.profile.ledger(from: start, to: now), from: start, to: now, granularity: .hour)
    }

    /// Only read while shown, like the day's history, so the panel doesn't redraw for it otherwise.
    @ViewBuilder private var lastTenDays: some View {
        let profile = recorder.profile
        let days = profile.days(10, endingAt: now)
        let since = days.first?.start ?? start
        DayChart(days: days, usesColor: usesColor, selection: $selectedDay)

        if let day = days.first(where: { $0.start == selectedDay }) {
            let end = min(Calendar.current.date(byAdding: .day, value: 1, to: day.start) ?? now, now)
            let report = profile.report(from: day.start, to: end, granularity: .hour)
            SelectedDayRow(day: day) { withAnimation(.snappy(duration: 0.25)) { selectedDay = nil } }
            appList(
                title: "Used the most on \(day.start.formatted(.dateTime.weekday(.wide)))", ledger: report.ledger, from: day.start, to: end,
                granularity: .hour)
        } else {
            if let average = AverageDay(days) {
                AverageDayRow(average: average)
            }
            appList(title: "Used the most battery", ledger: profile.ledger(from: since, to: now), from: since, to: now, granularity: .day)
        }
    }

    /// The apps, each opening onto its own use over the same time, then Display & System and while asleep: all from
    /// the same ledger, so they add up to the battery used, and say what Settings › Stats says for the same time.
    private func appList(
        title: LocalizedStringKey, ledger: BatteryLedger, from: Date, to: Date, granularity: UsageReport.Granularity
    ) -> some View {
        AppHistoryList(
            title: title, apps: ledger.apps.map { BatteryHistory.AppEnergy(app: $0.app, joules: $0.joules, batteryTime: nil) },
            sampledTime: ledger.sampledSeconds, rate: ledger.rate, ledger: ledger, openApp: $openApp, showsMore: $showsMoreApps
        ) { app in
            AppHistoryPeek(
                report: recorder.profile.appReport(for: app.id, from: from, to: to, granularity: granularity), app: app.app,
                more: { openHistory(app.id) })
        }
    }
}

/// "Last 24 Hours ›": opens and closes the history, like a disclosure group in a menu.
private struct DisclosureRow: View {
    let title: LocalizedStringKey
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.3)) { isExpanded.toggle() }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isExpanded ? Text("Shown") : Text("Hidden"))
        .accessibilityHint("Shows the battery level and the apps that used the most battery.")
    }
}
