import BatteryKit
import SwiftUI

/// What opens under the battery when Display & System is clicked: macOS's processes that have no slice of their own,
/// and what's left once they're counted, which is the screen and the rest of the hardware. macOS reports the whole
/// Mac's power, and each process's, but not the screen's or Wi‑Fi's on their own, so that part is one line, honestly
/// named, with what makes it smaller.
struct SystemDetailCard: View {
    let breakdown: SystemBreakdown?
    /// The whole Mac's draw, and what's left of it once the apps with slices are counted (this slice).
    var totalWatts: Double?
    var restWatts: Double?
    let openDisplaySettings: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: SystemIcons.displays)
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Display & System")
                        .font(.system(size: 12, weight: .semibold))
                    Text("The screen, Wi‑Fi and the parts of macOS with no slice of their own.")
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                if let totalWatts, let restWatts, totalWatts > 0 {
                    AccountedBar(total: totalWatts, rest: restWatts)
                }
                if let breakdown {
                    rows(breakdown)
                } else {
                    Text("Measuring…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Button("Displays Settings…", action: openDisplaySettings)
                    .buttonStyle(.link)
                    .font(.system(size: 11, weight: .medium))
            }
            Spacer(minLength: 0)
            DismissButton(action: close)
        }
        .padding(10)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Display and system")
    }

    private func rows(_ breakdown: SystemBreakdown) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            row(
                Text("Screen & hardware"), icon: SystemIcons.displays, watts: breakdown.hardwareWatts, estimated: false, emphasised: true,
                help:
                    "The screen's backlight, Wi‑Fi, memory, storage and the rest of the hardware: macOS reports them together, not one by one. A dimmer screen makes this smaller."
            )
            if !breakdown.processes.isEmpty {
                Text("macOS")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
                ForEach(breakdown.processes) { process in
                    row(
                        Text(verbatim: process.name), icon: SystemIcons.icon(forProcessNamed: process.name), watts: process.watts,
                        estimated: process.isEstimated, emphasised: false, help: nil)
                }
            }
        }
        .font(.system(size: 11))
        .animation(.snappy(duration: 0.3), value: breakdown.processes.map(\.pid))
    }

    private func row(_ title: Text, icon: NSImage, watts: Double, estimated: Bool, emphasised: Bool, help: LocalizedStringKey?) -> some View {
        HStack(spacing: 6) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 14, height: 14)
            title
                .fontWeight(emphasised ? .medium : .regular)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            Text(AppDetailCard.watts(watts, estimated: estimated))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
        }
        .help(help.map { Text($0) } ?? Text(estimated ? "Worked out from its CPU time: macOS doesn't show its energy." : ""))
        .accessibilityElement(children: .combine)
    }
}

/// "Of the 9.4 W your Mac draws, apps account for 6.1 W": a bar split between the apps and this slice, so it's plain how
/// much of the Mac's draw is measured app by app and how much is the rest.
private struct AccountedBar: View {
    let total: Double
    let rest: Double

    private var apps: Double { max(total - rest, 0) }
    private var appShare: Double { min(apps / total, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    Capsule()
                        .fill(.tint)
                        .frame(width: max(proxy.size.width * appShare - 1, 2))
                    Capsule()
                        .fill(.secondary.opacity(0.45))
                }
            }
            .frame(height: 4)
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(caption))
    }

    private var caption: String {
        let totalText = PowerFormat.watts(total)
        // Under a tenth of a watt left is the readings being a moment apart, not something drawing power.
        guard rest >= 0.1 else { return String(localized: "Apps account for all of the \(totalText) your Mac draws now.") }
        return String(
            localized:
                "Of the \(totalText) your Mac draws now, apps account for \(PowerFormat.watts(apps)) (\(HistoryText.share(appShare))). This is the other \(PowerFormat.watts(rest))."
        )
    }
}
