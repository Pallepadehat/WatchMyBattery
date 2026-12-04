import BatteryKit
import SwiftUI

/// "Display & System 9%" and "While Asleep 3%": the rest of the battery used, after the apps, in the list with them,
/// so the apps' shares aren't read as the whole battery, and the rows add up to the battery used. The screen and the
/// rest of the hardware aren't measured part by part, so they're one row, named for what's in it. Not buttons: there's
/// no app behind them to look closer at.
struct RestRow: View {
    /// One of the rows.
    struct Row: Identifiable {
        enum Kind: Hashable {
            case system
            case asleep
        }

        let kind: Kind
        /// Percentage points of the battery.
        let points: Double
        /// For its bar, against the apps': the energy it stands for (for while asleep, at the ledger's rate).
        let joules: Double

        var id: Kind { kind }
    }

    let row: Row
    /// The share of the Mac's energy while awake the apps account for.
    let appShare: Double?
    /// Its size against the hungriest app's, 0–1.
    let fraction: Double

    /// Below this many percentage points, a row is a sliver not worth a line.
    private static let smallestPoints = 0.5

    var body: some View {
        HStack(spacing: 7) {
            Self.icon(row.kind, size: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Self.title(row.kind))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(HistoryText.batteryPoints(row.points))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    // Room for the apps' chevrons, so the numbers line up.
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .hidden()
                }
                .font(.system(size: 12))
                GeometryReader { proxy in
                    Capsule()
                        .fill(.secondary.opacity(0.5))
                        .frame(width: max(proxy.size.width * fraction, 3))
                }
                .frame(height: 3)
            }
        }
        .help(Text(Self.help(row.kind, appShare: appShare)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Self.title(row.kind)))
        .accessibilityValue(
            Text("Used about \(HistoryText.batteryPoints(row.points)) of the battery. \(Self.help(row.kind, appShare: appShare))"))
    }

    // MARK: - Shared with Settings › Stats

    /// The rows worth showing for a ledger: each a little more than a sliver, once there's a rate to say it with.
    static func rows(_ ledger: BatteryLedger) -> [Row] {
        guard let rate = ledger.rate, rate > 0 else { return [] }
        var rows: [Row] = []
        if let points = ledger.systemPoints, points >= smallestPoints {
            rows.append(Row(kind: .system, points: points, joules: ledger.systemJoules))
        }
        if let points = ledger.asleepPoints, points >= smallestPoints {
            rows.append(Row(kind: .asleep, points: points, joules: points / rate))
        }
        return rows
    }

    static func title(_ kind: Row.Kind) -> LocalizedStringKey {
        switch kind {
        case .system: "Display & System"
        case .asleep: "While Asleep"
        }
    }

    @ViewBuilder static func icon(_ kind: Row.Kind, size: CGFloat) -> some View {
        switch kind {
        case .system:
            Image(nsImage: SystemIcons.displays)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        case .asleep:
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color.indigo.gradient, in: .rect(cornerRadius: size * 0.24, style: .continuous))
        }
    }

    /// What's in it.
    static func help(_ kind: Row.Kind, appShare: Double?) -> String {
        switch kind {
        case .system:
            guard let appShare else {
                return String(
                    localized:
                        "What the Mac used beyond the apps measured: the screen, Wi‑Fi and the rest of the hardware, macOS's own work, and apps too small to list."
                )
            }
            return String(
                localized:
                    "What the Mac used beyond the apps measured: the screen, Wi‑Fi and the rest of the hardware, macOS's own work, and apps too small to list. The apps account for \(HistoryText.share(appShare)) of what the Mac drew."
            )
        case .asleep:
            return String(
                localized:
                    "Battery used while the Mac slept, and the odd stretch when nothing was measured (WatchMyBattery wasn't running, say)."
            )
        }
    }
}
