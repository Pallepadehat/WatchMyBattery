import BatteryKit
import SwiftUI

/// One sleep: how it went, and everything that woke the Mac during it, in order, with how long it stayed up and what the
/// battery lost.
struct SleepDetail: View {
    let session: SleepSession
    let close: () -> Void

    var body: some View {
        Form {
            Section {
                MetricRow(metrics: metrics)
                    .padding(.vertical, 4)
            } header: {
                VStack(alignment: .leading, spacing: 6) {
                    StatsBackButton(title: "Sleep", help: "Back to all sleeps (⌘[)", action: close)
                    Text(verbatim: "\(session.start.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalizedFirst), \(session.hours)")
                }
            } footer: {
                if let reason = session.wakes?.endedBy {
                    StatsFootnote("What ended it: \(reason.title)")
                }
            }

            Section {
                if let wakes = session.wakes {
                    if wakes.runs.isEmpty {
                        Label("Nothing woke your Mac. It slept right through.", systemImage: "checkmark.circle.fill")
                            .labelStyle(InlineIconLabelStyle(color: .green))
                    } else {
                        ForEach(wakes.runs) { run in
                            WakeRunRow(run: run, showsDrain: !session.wasPluggedIn)
                        }
                    }
                } else {
                    Text("macOS no longer has its log from this sleep. It keeps about a week.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("What Woke It")
            } footer: {
                if session.wakes?.runs.isEmpty == false {
                    StatsFootnote(
                        "A Mac asleep wakes for a few seconds at a time with its screen dark. Wakes for the same reason close together are one row. The percentage is what the battery lost from each wake until the next."
                    )
                }
            }
        }
    }

    private var metrics: [MetricItem] {
        var items = [MetricItem(title: Text("Asleep"), value: DurationText.short(session.duration))]
        if let used = session.used { items.append(MetricItem(title: Text("Battery Used"), value: PercentFormat.level(used))) }
        if let rate = session.perHour {
            items.append(MetricItem(title: Text("Drain"), value: RestText.rate(rate), color: session.drain.color))
        }
        if let wakes = session.wakes {
            items.append(MetricItem(title: Text("Wakes"), value: wakes.count.formatted()))
            if wakes.count > 0 { items.append(MetricItem(title: Text("Awake"), value: WakeText.awake(wakes.awake))) }
        }
        return items
    }
}

/// "Network  02:10 – 03:05 · 40 wakes · awake 4m   −2%"
private struct WakeRunRow: View {
    let run: WakeTimeline.Run
    let showsDrain: Bool

    var body: some View {
        HStack(spacing: 10) {
            SettingIcon(symbol: run.reason.symbol, color: run.reason.color, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(run.reason.title)
                Text(facts)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            if showsDrain, run.used > 0 {
                Text(PercentFormat.level(run.used))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .help(run.reason.detail)
        .accessibilityElement(children: .combine)
    }

    private var facts: String {
        let start = run.start.formatted(date: .omitted, time: .shortened)
        let awake = String(localized: "awake \(WakeText.awake(run.awake))")
        guard run.count > 1 else { return [start, awake].joined(separator: " · ") }
        return ["\(start) – \(run.end.formatted(date: .omitted, time: .shortened))", WakeText.count(run.count), awake].joined(separator: " · ")
    }
}

/// What woke the Mac over the recent sleeps, by reason.
struct WakeReasonsSection: View {
    let timelines: [WakeTimeline]

    var body: some View {
        let totals = WakeTimeline.totals(of: timelines)
        if let most = totals.first?.count {
            Section {
                ForEach(totals) { total in
                    HStack(spacing: 10) {
                        SettingIcon(symbol: total.reason.symbol, color: total.reason.color, size: 22)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(total.reason.title)
                                Spacer(minLength: 8)
                                Text(facts(total))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            ShareBar(fraction: Double(total.count) / Double(max(most, 1)), tint: total.reason.color)
                            Text(total.reason.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("What Woke Your Mac")
            } footer: {
                StatsFootnote("From macOS's own power log, over the sleeps above. Open one for its wakes, one by one.")
            }
        }
    }

    private func facts(_ total: WakeTimeline.Total) -> String {
        var parts = [WakeText.count(total.count), String(localized: "awake \(WakeText.awake(total.awake))")]
        if total.used > 0 { parts.append(PercentFormat.level(total.used)) }
        return parts.joined(separator: " · ")
    }
}
