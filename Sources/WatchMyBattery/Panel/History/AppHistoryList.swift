import BatteryKit
import Charts
import SwiftUI

/// The apps that used the most battery, with a bar for their share and how much of the battery each used. Three to start
/// with, more on request; click one to open a closer look under it.
struct AppHistoryList<Peek: View>: View {
    let title: LocalizedStringKey
    let apps: [BatteryHistory.AppEnergy]
    /// How much time on battery was measured; with little of it, there's not much to say yet.
    let sampledTime: TimeInterval
    /// Percentage points of the battery per joule, to say how much of it each app used.
    let rate: Double?
    /// Where the battery went, for the rows after the apps: Display & System, and while asleep.
    let ledger: BatteryLedger
    @Binding var openApp: String?
    @Binding var showsMore: Bool
    @ViewBuilder let peek: (BatteryHistory.AppEnergy) -> Peek

    // Computed: a generic type can't have static stored properties.
    private static var count: Int { 3 }
    private static var moreCount: Int { 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if apps.count > Self.count {
                    Button(showsMore ? "Show Fewer" : "Show More") {
                        withAnimation(.snappy(duration: 0.3)) { showsMore.toggle() }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11, weight: .medium))
                }
            }

            if apps.isEmpty {
                Text(
                    sampledTime > 0
                        ? "No app has used much battery."
                        : "Apps are measured every few minutes while on battery, and show up here."
                )
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                rows
            }
        }
    }

    @ViewBuilder private var rows: some View {
        let shown = Array(apps.prefix(showsMore ? Self.moreCount : Self.count))
        let most = shown.first?.joules ?? 1
        let all = apps.reduce(0) { $0 + $1.joules }
        ForEach(shown) { app in
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.snappy(duration: 0.3)) { openApp = openApp == app.id ? nil : app.id }
                } label: {
                    AppHistoryRow(
                        app: app, fraction: most > 0 ? app.joules / most : 0, share: all > 0 ? app.joules / all : 0, rate: rate,
                        isOpen: openApp == app.id)
                }
                .buttonStyle(.plain)
                if openApp == app.id {
                    peek(app)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .transition(.opacity)
        }
        ForEach(RestRow.rows(ledger)) { row in
            RestRow(row: row, appShare: ledger.appShare, fraction: most > 0 ? min(row.joules / most, 1) : 0)
                .padding(.top, 1)
        }
    }
}

/// An app in the list: its icon, its name over a bar for its share, and how much of the battery it used.
private struct AppHistoryRow: View {
    let app: BatteryHistory.AppEnergy
    /// Its energy compared with the hungriest app's, 0–1.
    let fraction: Double
    /// Its share of what the apps used, 0–1, for when there's no rate yet.
    let share: Double
    let rate: Double?
    let isOpen: Bool

    @State private var isHovered = false

    var body: some View {
        let look = AppLook.of(app.app)
        HStack(spacing: 7) {
            Image(nsImage: look.icon)
                .resizable()
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(app.app.name)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(used)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .help(usedHelp)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .opacity(isOpen || isHovered ? 1 : 0)
                }
                .font(.system(size: 12))
                GeometryReader { proxy in
                    Capsule()
                        .fill(look.tint)
                        .frame(width: max(proxy.size.width * fraction, 3))
                }
                .frame(height: 3)
            }
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.app.name)
        .accessibilityValue(usedHelp)
        .accessibilityHint(isOpen ? Text("Hides its history.") : Text("Shows its history."))
        .accessibilityAddTraits(.isButton)
    }

    /// "6%" of the battery; until this Mac's rate is known, its share of what the apps used.
    private var used: String { HistoryText.batteryUse(joules: app.joules, rate: rate) ?? HistoryText.share(share) }

    private var usedHelp: Text {
        if let use = HistoryText.batteryUse(joules: app.joules, rate: rate) { return Text("Used about \(use) of the battery") }
        return Text("\(HistoryText.share(share)) of what the apps used")
    }
}

/// A closer look at one app, under its row: its use over the same time, a line about it, and the way to its full
/// history in Settings.
struct AppHistoryPeek: View {
    let report: AppUsageReport?
    let app: BatteryHistory.AppIdentity
    let more: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let report {
                AppSparkline(report: report, tint: AppLook.of(app).tint)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let report {
                    ViewThatFits(in: .horizontal) {
                        Text(HistoryText.peekFacts(report))
                        Text(HistoryText.peekFacts(report, brief: true))
                    }
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                Button(action: more) {
                    HStack(spacing: 2) {
                        Text("History")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                    }
                }
                .buttonStyle(.link)
                .fontWeight(.medium)
                .help("\(app.name)'s battery use, day by day, in Settings.")
            }
            .font(.system(size: 11))
        }
        .padding(.leading, 25)
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
    }
}

/// An app's use as a small bar chart with no axes: only the shape matters here, and its two ends are named below
/// it ("24h ago … now", "Mon … Today").
private struct AppSparkline: View {
    let report: AppUsageReport
    let tint: Color

    var body: some View {
        let values = report.periods.map { $0.batteryTime ?? $0.joules }
        let top = max(values.max() ?? 0, .leastNonzeroMagnitude)
        VStack(spacing: 3) {
            Chart {
                RuleMark(y: .value("None", 0))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(.quaternary)
                ForEach(Array(report.periods.enumerated()), id: \.element.id) { index, period in
                    if values[index] > 0 {
                        let half = report.granularity == .hour ? 0.33 : 0.27
                        RectangleMark(
                            xStart: .value("From", Double(index) - half), xEnd: .value("To", Double(index) + half),
                            yStart: .value("None", 0), yEnd: .value("Used", max(values[index] / top, 0.06))
                        )
                        .cornerRadius(1.5)
                        .foregroundStyle(tint.gradient)
                    }
                }
            }
            .chartXScale(domain: -0.5...Double(max(report.periods.count, 1)) - 0.5)
            .chartYScale(domain: 0...1)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 30)

            HStack {
                Text(leadingLabel)
                Spacer()
                Text(trailingLabel)
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(report.app.name), battery used over time"))
    }

    private var leadingLabel: String {
        guard let first = report.periods.first?.start else { return "" }
        switch report.granularity {
        case .hour: return isUpToNow ? String(localized: "24h ago") : first.formatted(date: .omitted, time: .shortened)
        case .day, .week: return first.formatted(.dateTime.weekday(.abbreviated))
        }
    }

    private var trailingLabel: String {
        guard let last = report.periods.last else { return "" }
        if isUpToNow { return report.granularity == .hour ? String(localized: "Now") : String(localized: "Today") }
        return last.end.formatted(date: .omitted, time: .shortened)
    }

    /// The report runs up to now, rather than being a day picked in the past.
    private var isUpToNow: Bool { (report.periods.last?.end ?? .distantPast).timeIntervalSinceNow > -5 * 60 }
}
