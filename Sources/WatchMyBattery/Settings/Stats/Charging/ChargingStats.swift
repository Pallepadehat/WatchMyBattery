import BatteryKit
import SwiftUI

/// Stats › Charging: how long the Mac spends on the charger, and what the battery does there: charging, held at its
/// limit, or sitting full. How often it reaches its limit, and how long it stays plugged in after. And, from that,
/// what would be kinder to the battery.
struct ChargingStats: View {
    /// How long sitting full, held at the limit, or plugged in after charging, is worth a note.
    private enum Notable {
        static let full: TimeInterval = 2 * 3600
        static let holding: TimeInterval = 3600
        static let pluggedInAfter: TimeInterval = 6 * 3600
    }

    let model: AppModel

    @AppStorage("chargingStatsDays") private var days = 7
    @State private var report: VitalsReport?
    @State private var now = Date()

    var body: some View {
        Form {
            if !model.battery.snapshot.hasBattery {
                Section {
                    Text("This Mac has no battery.")
                        .foregroundStyle(.secondary)
                }
            } else if !model.settings.recordsHistory {
                HistoryOffSection(model: model)
            } else {
                timeSection
                careSection
                Section {
                    ChargeLimitStatusRow(model: model)
                }
            }
        }
        .task(id: ReportKey(days: shownDays, revision: model.history.vitalsRevision, hour: Calendar.current.dateInterval(of: .hour, for: now)?.start)) {
            let period = VitalsPeriod(days: shownDays)
            report = model.history.vitals.report(from: period.start(endingAt: now), to: now, granularity: period.granularity)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
                now = Date()
            }
        }
    }

    private struct ReportKey: Equatable {
        let days: Int
        let revision: Int
        let hour: Date?
    }

    /// The chosen period, or a week, or the longest the history keeps.
    private var shownDays: Int {
        let available = VitalsPeriod.available(keeping: model.settings.historyRetention)
        return available.contains { $0.days == days } ? days : available.first { $0.days == 7 }?.days ?? available.last?.days ?? 7
    }

    // MARK: - Sections

    private var timeSection: some View {
        Section {
            if let report {
                let time = report.whole.charge
                if time.isEmpty {
                    StatsEmptyState(
                        symbol: "bolt.fill", color: .green, title: "Charging Stats Start Now",
                        message:
                            "Every few minutes, WatchMyBattery notes whether your Mac is on battery, charging, held at its limit or sitting full. Check back once it's been on the charger for a while."
                    )
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        ChargeSplit(time: time)
                        Divider()
                        MetricRow(metrics: metrics(time, report: report))
                        ChargeTimeChart(report: report)
                    }
                    .padding(.vertical, 6)
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, minHeight: 200)
            }
        } header: {
            HStack {
                Text("Where the Time Went")
                Spacer()
                VitalsPeriodPicker(days: $days, shownDays: shownDays, retention: model.settings.historyRetention)
            }
        } footer: {
            Text("From a reading every five minutes while the Mac is awake, from WatchMyBattery 0.5.1 on.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var careSection: some View {
        let notes = careNotes
        if !notes.isEmpty {
            Section {
                ForEach(notes) { note in
                    CareNoteRow(note: note)
                }
            } header: {
                Text("Battery Care")
            }
        }
    }

    // MARK: - Figures

    /// Days with any readings in them, for "a day" averages: a Mac that was off for a week shouldn't halve them.
    private func activeDays(_ report: VitalsReport) -> Int {
        guard shownDays > 1 else { return 1 }
        if report.granularity == .day { return max(report.periods.filter { !$0.charge.isEmpty }.count, 1) }
        return max(Int((report.whole.charge.total / (24 * 3600)).rounded(.up)), 1)
    }

    private func metrics(_ time: ChargeTime, report: VitalsReport) -> [MetricItem] {
        let days = activeDays(report)
        var metrics = [
            MetricItem(
                title: Text("Plugged In"), value: HistoryText.duration(time.pluggedIn / Double(days)), unit: days > 1 ? Text("a day") : nil,
                help: Text("\(HistoryText.duration(time.pluggedIn)) on the charger in all.")),
            MetricItem(
                title: Text("Reached Limit"), value: time.limitReached.formatted(), unit: Text(time.limitReached == 1 ? "time" : "times"),
                help: Text("How many times it finished charging, at its limit or full.")),
        ]
        if let held = time.heldPerArrival {
            metrics.append(
                MetricItem(
                    title: Text("Plugged In After"), value: HistoryText.duration(held), unit: Text("on average"), color: .teal,
                    help: Text("How long it stays on the charger once it's reached its limit, on average.")))
        }
        return metrics
    }

    /// What's worth knowing about the period's charging, for the battery's sake; none until there's some.
    private var careNotes: [CareNote] {
        guard let time = report?.whole.charge, !time.isEmpty else { return [] }
        var notes: [CareNote] = []
        if let note = sittingFullNote(time) { notes.append(note) }
        let limit = model.chargeLimit
        if time.holding >= Notable.holding {
            notes.append(
                CareNote(
                    symbol: "checkmark.shield.fill", color: .teal,
                    title: String(localized: "Spared \(HistoryText.duration(time.holding)) at full"),
                    detail: limit.isLimited
                        ? String(localized: "Your \(ChargingPane.percent(limit.limit)) charge limit held the battery below full while it was plugged in.")
                        : String(localized: "Optimized Battery Charging held the battery below full while it was plugged in.")))
        }
        if let held = time.heldPerArrival, held >= Notable.pluggedInAfter, time.limitReached >= 2 {
            notes.append(
                CareNote(
                    symbol: "powerplug.fill", color: .gray,
                    title: String(localized: "Usually plugged in \(HistoryText.duration(held)) after charging"),
                    detail: limit.isLimited || time.full < time.holding
                        ? String(localized: "That's fine with a limit: the battery rests while the Mac runs from the charger.")
                        : String(localized: "Long stretches full are what a charge limit is for.")))
        }
        return notes
    }

    /// Long at 100%: with the way to a limit, when there's none on.
    private func sittingFullNote(_ time: ChargeTime) -> CareNote? {
        guard time.full >= Notable.full else { return nil }
        let limit = model.chargeLimit
        let title = String(localized: "Sat at 100% for \(HistoryText.duration(time.full))")
        if !limit.isSupported {
            return CareNote(
                symbol: "exclamationmark.triangle.fill", color: .orange, title: title,
                detail: String(
                    localized:
                        "A battery wears fastest when it's kept full. Optimized Battery Charging, in System Settings, holds it at 80% when it learns your routine."
                ),
                action: .init(title: "Open Battery Settings…") { model.openBatterySettings() })
        }
        if !limit.isLimited {
            return CareNote(
                symbol: "exclamationmark.triangle.fill", color: .orange, title: title,
                detail: String(localized: "A battery wears fastest when it's kept full. A charge limit of 80% holds it lower while it's plugged in."),
                action: .init(title: "Set a Charge Limit…") { model.settingsPane = .charging })
        }
        return CareNote(
            symbol: "bolt.badge.clock.fill", color: .orange, title: title,
            detail: String(localized: "Charging to full once in a while is fine. If it's often, that was time the limit wasn't on."))
    }
}

/// Something about the period worth knowing, for the battery's sake.
private struct CareNote: Identifiable {
    struct Action {
        let title: LocalizedStringKey
        let perform: () -> Void
    }

    let symbol: String
    let color: Color
    let title: String
    let detail: String
    var action: Action?

    var id: String { title }
}

private struct CareNoteRow: View {
    let note: CareNote

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SettingIcon(symbol: note.symbol, color: note.color, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title)
                Text(note.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let action = note.action {
                Button(action.title, action: action.perform)
            }
        }
    }
}

/// The charge limit as it is, with the way to change it.
private struct ChargeLimitStatusRow: View {
    let model: AppModel

    var body: some View {
        let limit = model.chargeLimit
        LabeledContent {
            Button(limit.isSupported ? "Change…" : "Open…") {
                if limit.isSupported { model.settingsPane = .charging } else { model.openBatterySettings() }
            }
        } label: {
            SettingLabel("Charge Limit", symbol: limit.isLimited ? "battery.75percent" : "battery.100percent", color: .green) {
                if !limit.isSupported {
                    Text("Optimized Battery Charging is in System Settings › Battery.")
                } else if limit.isLimited {
                    Text("Charging stops at \(ChargingPane.percent(limit.limit)) while plugged in.")
                } else {
                    Text("Off: it charges all the way.")
                }
            }
        }
    }
}

/// Settings › Charging's way to the stats: the last week on the charger in a line.
struct ChargingStatsLink: View {
    let model: AppModel
    @State private var time: ChargeTime?

    var body: some View {
        LabeledContent {
            Button("Show Stats") { model.openSettings(.stats, tab: .charging) }
        } label: {
            SettingLabel("The Last 7 Days", symbol: "chart.bar.fill", color: .green) {
                if let time, !time.isEmpty {
                    Text(summary(time))
                } else {
                    Text("How long it's plugged in, held at its limit and sitting full.")
                }
            }
        }
        .task(id: model.history.vitalsRevision) {
            let now = Date()
            time = model.history.vitals.report(from: VitalsPeriod(days: 7).start(endingAt: now), to: now, granularity: .day).whole.charge
        }
    }

    private func summary(_ time: ChargeTime) -> String {
        var parts = [String(localized: "Plugged in \(HistoryText.duration(time.pluggedIn))")]
        if time.holding > 0 { parts.append(String(localized: "held at the limit \(HistoryText.duration(time.holding))")) }
        if time.full > 0 { parts.append(String(localized: "full \(HistoryText.duration(time.full))")) }
        return parts.joined(separator: " · ")
    }
}
