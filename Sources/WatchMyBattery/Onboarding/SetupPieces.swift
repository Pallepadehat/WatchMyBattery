import BatteryKit
import SwiftUI

// What the setup's pages are built from: rows in groups, like System Settings', and the battery that charges as you go.

/// A group of ``SetupRow``s on one rounded surface.
struct SetupGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.vertical, 3)
            .background(.primary.opacity(0.04), in: .rect(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.06), lineWidth: 1))
    }
}

/// An icon, a title over a line about it, and a control at the end, with a line above every row but the first.
struct SetupRow<Control: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String
    let color: Color
    var isFirst = false
    var height: CGFloat = 54
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 11) {
            SettingIcon(symbol: symbol, color: color, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 12)
        .frame(minHeight: height)
        .overlay(alignment: .top) {
            if !isFirst { Divider().padding(.leading, 49).padding(.trailing, 12) }
        }
    }
}

/// A ``SetupRow`` with a switch.
struct SetupToggle: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String
    let color: Color
    var isFirst = false
    var height: CGFloat = 54
    @Binding var isOn: Bool

    var body: some View {
        SetupRow(title: title, detail: detail, symbol: symbol, color: color, isFirst: isFirst, height: height) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

/// How far along the setup is: the menu bar's own battery, charging a little fuller with every page.
struct SetupProgress: View {
    let step: Int
    let count: Int

    var body: some View {
        let level = Double(step) / Double(max(count - 1, 1))
        ChargingBattery(percentage: 100 * level)
            .animation(.smooth(duration: 0.9), value: level)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Step \(step + 1) of \(count)"))
    }

    /// Animatable, so the liquid rises to its new level rather than jumping there.
    private struct ChargingBattery: View, Animatable {
        var percentage: Double
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private static let scale: CGFloat = 2

        var animatableData: Double {
            get { percentage }
            set { percentage = newValue }
        }

        var body: some View {
            let snapshot = BatterySnapshot(
                percentage: Int(percentage.rounded()), powerSource: .powerAdapter, chargeState: .charging, timeRemaining: nil)
            if reduceMotion {
                MotionPreview(snapshot: snapshot, motion: nil, scale: Self.scale)
            } else {
                let icon = BatteryIcon(snapshot: snapshot, usesColor: true)
                let size = icon.image().size
                PlayingBattery(icon: icon, scale: Self.scale)
                    .frame(width: size.width * Self.scale, height: size.height * Self.scale)
            }
        }
    }

    /// Played by Core Animation, as in the menu bar, so the app sleeps while the liquid moves.
    private struct PlayingBattery: NSViewRepresentable {
        let icon: BatteryIcon
        let scale: CGFloat

        func makeNSView(context: Context) -> MenuBarMotionView { MenuBarMotionView(magnification: scale) }

        func updateNSView(_ view: MenuBarMotionView, context: Context) {
            var icon = icon
            icon.motion = .liquid
            view.play(icon, in: view.frame)
        }

        static func dismantleNSView(_ view: MenuBarMotionView, coordinator: ()) { view.stop() }
    }
}
