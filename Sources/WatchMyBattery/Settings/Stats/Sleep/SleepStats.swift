import BatteryKit
import SwiftUI

/// Stats › Sleep: how the last sleeps went, how much each used and what woke the Mac, how fast the battery goes with the
/// display off or the lid closed, and what keeps the Mac awake. Each sleep opens a page with its wakes.
struct SleepStats: View {
    let model: AppModel
    @State private var opened: SleepSession.ID?
    @State private var report: HiddenDrainReport?

    /// `opened` opens a sleep's page, for previews.
    init(model: AppModel, opened: SleepSession.ID? = nil) {
        self.model = model
        _opened = State(initialValue: opened)
    }

    var body: some View {
        ZStack {
            if let opened, let session = model.sleep.log.sessions.first(where: { $0.id == opened }) {
                SleepDetail(session: session) { show(nil) }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                overview
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .onAppear { model.sleep.startReadingHolders(for: .settings) }
        .onDisappear { model.sleep.stopReadingHolders(for: .settings) }
        .task { await model.sleep.readWakes() }
        .task(id: model.history.hiddenDrain.revision) { report = model.history.hiddenDrain.log.report(days: BackgroundStats.days) }
    }

    private func show(_ session: SleepSession.ID?) {
        withAnimation(.snappy(duration: 0.3)) { opened = session }
    }

    private var overview: some View {
        let log = model.sleep.log
        let recent = Array(log.recent(since: .distantPast).prefix(14))
        let report = report ?? model.history.hiddenDrain.log.report(days: BackgroundStats.days)
        return Form {
            if !recent.isEmpty {
                Section {
                    MetricRow(metrics: metrics(recent, typical: log.typicalPerHour))
                        .padding(.vertical, 4)
                } header: {
                    Text("Recent Sleeps")
                }
            }

            Section {
                if recent.isEmpty {
                    StatsEmptyState(
                        symbol: "moon.zzz.fill", color: .purple, title: "No Sleeps Yet",
                        message: "Each sleep shows here once your Mac has slept and woken with WatchMyBattery running, with how much battery it used.")
                } else {
                    ForEach(recent) { session in
                        SleepHistoryRow(session: session) { show(session.id) }
                    }
                }
            } header: {
                if recent.isEmpty { Text("Recent Sleeps") }
            } footer: {
                if log.typicalPerHour != nil {
                    Text("About 1% an hour or less is normal asleep on battery.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            WakeReasonsSection(timelines: recent.compactMap(\.wakes))

            RestSection(report: report)

            Section {
                if model.sleep.holders.isEmpty {
                    Label("Nothing is keeping your Mac awake.", systemImage: "checkmark.circle.fill")
                        .labelStyle(InlineIconLabelStyle(color: .green))
                } else {
                    ForEach(model.sleep.holders) { holder in
                        AwakeHolderRow(holder: holder)
                    }
                }
            } header: {
                Text("Keeping Your Mac Awake")
            } footer: {
                Text(
                    "Apps ask macOS not to sleep to finish a download, play something, or keep a call going. One that forgets to stop keeps the Mac awake with the lid closed, or long after you've walked away."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }

            KeptAwakeSection(awake: report.awake)

            Section {
                LabeledContent {
                    Button("Open…") { model.openBatterySettings() }
                } label: {
                    SettingLabel("Wake for Network Access", symbol: "wifi", color: .blue) {
                        Text("Often why a Mac uses battery asleep. Turn it off in System Settings › Battery › Options.")
                    }
                }
            } header: {
                Text("Tip")
            }
        }
    }

    private func metrics(_ sessions: [SleepSession], typical: Double?) -> [MetricItem] {
        let used = sessions.compactMap(\.used)
        let asleep = sessions.reduce(0) { $0 + $1.duration } / Double(max(sessions.count, 1))
        let heavy = sessions.filter { $0.drain == .heavy || $0.drain == .elevated }.count
        return [
            MetricItem(
                title: Text("Typical Drain"), value: typical.map { String(localized: "\($0.formatted(.number.precision(.fractionLength(1))))%/h") } ?? "–"),
            MetricItem(title: Text("Average Sleep"), value: DurationText.short(asleep)),
            MetricItem(
                title: Text("Used Asleep"), value: HistoryText.points(Double(used.reduce(0, +))),
                unit: Text("in \(sessions.count) sleeps")),
            MetricItem(
                title: Text("Heavy"), value: heavy.formatted(), color: heavy > 0 ? .orange : .primary,
                help: Text("Sleeps that used more than they should.")),
        ]
    }
}

/// "Yesterday, 23:10 – 07:22 · 8h 12m · 212 wakes  6%  0.7%/h", opening the sleep's page.
private struct SleepHistoryRow: View {
    let session: SleepSession
    let open: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Circle()
                    .fill(session.drain.color)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.start.formatted(.relative(presentation: .named, unitsStyle: .wide)).capitalizedFirst)
                    Text(facts)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                if let used = session.used {
                    Text(PercentFormat.level(used))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if let rate = session.perHour {
                        Text(RestText.rate(rate))
                            .font(.system(.callout, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(session.drain.color)
                            .frame(minWidth: 56, alignment: .trailing)
                    }
                } else {
                    Text("Plugged in")
                        .foregroundStyle(.tertiary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isHovered ? .secondary : .tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Shows what woke your Mac.")
    }

    private var facts: String {
        var parts = [session.hours, DurationText.short(session.duration)]
        if let wakes = session.wakes, wakes.count > 0 { parts.append(WakeText.count(wakes.count)) }
        return parts.joined(separator: " · ")
    }
}

extension SleepSession {
    /// "23:10 – 07:22"
    var hours: String {
        "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    }
}

extension SleepDrain {
    var color: Color {
        switch self {
        case .heavy: .red
        case .elevated: .orange
        case .normal: .green
        case .unknown: .gray.opacity(0.5)
        }
    }
}
