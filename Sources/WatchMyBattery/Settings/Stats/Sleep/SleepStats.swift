import BatteryKit
import SwiftUI

/// Stats › Sleep: how the last sleeps went and how much each used, and what's keeping the Mac awake now.
struct SleepStats: View {
    let model: AppModel

    var body: some View {
        let log = model.sleep.log
        let recent = Array(log.recent(since: .distantPast).prefix(14))
        Form {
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
                        SleepHistoryRow(session: session)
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
        .onAppear { model.sleep.startReadingHolders(for: .settings) }
        .onDisappear { model.sleep.stopReadingHolders(for: .settings) }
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

/// "Yesterday, 23:10 – 07:22  8h 12m · 6% used  0.7%/h"
private struct SleepHistoryRow: View {
    let session: SleepSession

    var body: some View {
        LabeledContent {
            if let used = session.used {
                HStack(spacing: 10) {
                    Text((Double(used) / 100).formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if let rate = session.perHour {
                        Text(String(localized: "\(rate.formatted(.number.precision(.fractionLength(1))))%/h"))
                            .font(.system(.callout, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(color)
                            .frame(minWidth: 56, alignment: .trailing)
                    }
                }
            } else {
                Text("Plugged in")
                    .foregroundStyle(.tertiary)
            }
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.start.formatted(.relative(presentation: .named, unitsStyle: .wide)).capitalizedFirst)
                    Text(
                        "\(session.start.formatted(date: .omitted, time: .shortened)) – \(session.end.formatted(date: .omitted, time: .shortened)) · \(DurationText.short(session.duration))"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }
        }
    }

    private var color: Color {
        switch session.drain {
        case .heavy: .red
        case .elevated: .orange
        case .normal: .green
        case .unknown: .gray.opacity(0.5)
        }
    }
}
