import BatteryKit
import SwiftUI

/// "Battery Health  Normal · 88% · 564 cycles", under the time.
struct HealthRow: View {
    let health: BatteryHealth

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Battery Health")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            // Everything if it fits; otherwise the least important parts go first, the cycle count, then the capacity.
            ViewThatFits(in: .horizontal) {
                summary(details(includingCycles: true))
                summary(details(includingCycles: false))
                summary(nil)
            }
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .help(
            "Maximum capacity is how much charge the battery holds compared with when it was new. A charge cycle is using 100% of its capacity, in total, not necessarily all at once."
        )
        .accessibilityElement(children: .combine)
    }

    private func summary(_ details: String?) -> some View {
        HStack(spacing: 6) {
            if health.condition == .serviceRecommended {
                Label("Service Recommended", systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.orange)
                    .fontWeight(.medium)
            }
            if let details, !details.isEmpty {
                Text(details)
                    .monospacedDigit()
            }
        }
        .fixedSize()
    }

    private func details(includingCycles: Bool) -> String {
        var parts: [String] = []
        if health.condition == .normal { parts.append(String(localized: "Normal")) }
        if let capacity = health.maximumCapacity {
            parts.append(capacity.formatted(.percent.precision(.fractionLength(0))))
        }
        if includingCycles, let cycles = health.cycleCount {
            parts.append(String(localized: "\(cycles) cycles"))
        }
        return parts.joined(separator: " · ")
    }
}
