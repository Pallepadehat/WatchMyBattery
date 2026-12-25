import BatteryKit
import SwiftUI

/// The panel under the menu bar, in small: what the setup shows for each choice. It has the panel's own
/// battery, over rows drawn like the panel's, with made-up numbers: the real ones need a history to show anything.
struct PanelThumbnail: View {
    let features: FeatureSet
    let wallpaper: Wallpaper
    /// How large the panel is, next to the real one.
    var scale: CGFloat = 0.47
    /// Off, only the menu bar shows; the panel drops down as it turns on.
    var isOpen = true

    @Environment(\.colorScheme) private var colorScheme

    private static let barHeight: CGFloat = 20

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
                .overlay {
                    if let picture = wallpaper.picture {
                        Image(nsImage: picture)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color(white: colorScheme == .dark ? 0.2 : 0.75)
                    }
                }
            PanelPicture(features: features)
                .frame(width: BatteryPanelView.width)
                .fixedSize()
                .scaleEffect(scale * (isOpen ? 1 : 0.9), anchor: .top)
                .frame(width: BatteryPanelView.width * scale, height: 0, alignment: .top)
                .opacity(isOpen ? 1 : 0)
                .padding(.top, Self.barHeight + 5)
        }
        .overlay(alignment: .top) { menuBar }
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
        .accessibilityHidden(true)
    }

    private var menuBar: some View {
        let icon = BatteryIcon(snapshot: PanelPicture.sample, usesColor: false, drawsForDarkBar: wallpaper.isDark).image()
        return HStack(spacing: 9) {
            Image(systemName: "wifi")
            Image(nsImage: icon)
                .renderingMode(.template)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.white.opacity(isOpen ? 0.25 : 0), in: .rect(cornerRadius: 4, style: .continuous))
            Image(systemName: "switch.2")
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(wallpaper.isDark ? .white : .black)
        .frame(maxWidth: .infinity)
        .frame(height: Self.barHeight)
    }
}

/// The panel with made-up numbers, at its real size.
private struct PanelPicture: View {
    let features: FeatureSet
    @Environment(\.colorScheme) private var colorScheme

    static let sample = BatterySnapshot(percentage: 82, powerSource: .battery, chargeState: .discharging, timeRemaining: 6.5 * 3600)

    /// The whole Mac's power draw, which the apps are a share of.
    private static let systemWatts = 9.0

    /// Apps every Mac has, as if they were running.
    private static let apps: [AppUsage] = [("com.apple.Safari", 1.7), ("com.apple.Music", 1.0), ("com.apple.FaceTime", 0.7)]
        .enumerated().compactMap { index, sample in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: sample.0) else { return nil }
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            return AppUsage(
                id: pid_t(-1 - index), name: sample.0, bundleIdentifier: sample.0, icon: icon,
                tint: IconTint.color(of: icon, for: sample.0), watts: sample.1)
        }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            gauge
                .padding(.top, 14)
            VStack(spacing: 5) {
                row("Time left", TimeFormat.clock(6.5 * 3600))
                if features.isOn(.health) {
                    row("Battery Health", PercentFormat.level(96))
                    row(
                        "Temperature",
                        Measurement(value: 31, unit: UnitTemperature.celsius).formatted(
                            .measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(0)))))
                }
                if features.isOn(.charging) { row("Charge Limit", PercentFormat.level(80)) }
                HStack {
                    Text("Low Power Mode").foregroundStyle(.secondary)
                    Spacer()
                    Capsule()
                        .fill(.primary.opacity(0.15))
                        .frame(width: 28, height: 16)
                        .overlay(alignment: .leading) { Circle().fill(.white).padding(2) }
                }
            }
            .padding(.top, 10)
            if features.isOn(.accessories) {
                section("Accessories") {
                    accessory("airpodspro", "AirPods Pro", 0.84)
                    accessory("magicmouse.fill", "Magic Mouse", 0.62)
                }
            }
            if features.isOn(.sleep) {
                section("Sleep") { row("Last Sleep", PercentFormat.level(3)) }
            }
            if features.isOn(.history) {
                section("Last 24 Hours") { chart }
            }
        }
        .font(.system(size: 12))
        .padding(16)
        .background(Color(nsColor: colorScheme == .dark ? .windowBackgroundColor : .controlBackgroundColor))
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Battery").font(.system(size: 13, weight: .bold))
                Spacer()
                Text(PercentFormat.level(Self.sample.percentage)).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            Text("Power Source: Battery").foregroundStyle(.secondary)
        }
    }

    /// The panel's own battery, only to look at.
    private var gauge: some View {
        BatteryGauge(
            snapshot: Self.sample, apps: Self.apps, estimates: Estimates(snapshot: Self.sample, systemWatts: Self.systemWatts),
            centerLabel: .timeRemaining, usesColor: false, animatesCharging: false, focusedApp: .constant(nil), quit: { _ in },
            confirmQuit: { _ in }, exclude: nil, systemWatts: 1.2
        )
        .disabled(true)
        .allowsHitTesting(false)
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
                .padding(.bottom, 2)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(.top, 11)
        .transition(.opacity)
    }

    private func accessory(_ symbol: String, _ name: String, _ level: Double) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .frame(width: 22, height: 22)
                .background(.primary.opacity(0.08), in: .circle)
            Text(verbatim: name)
            Spacer()
            Circle()
                .stroke(.primary.opacity(0.12), lineWidth: 2.5)
                .overlay { Circle().trim(from: 0, to: level).stroke(.green, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)) }
                .frame(width: 12, height: 12)
            Text(PercentFormat.share(level)).monospacedDigit()
        }
    }

    /// A day: down from full, a charge, and down again.
    private var chart: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<24, id: \.self) { hour in
                let isCharging = (12...14).contains(hour)
                let level = hour < 12 ? 0.98 - 0.052 * Double(hour) : isCharging ? 0.55 + 0.2 * Double(hour - 12) : 0.95 - 0.018 * Double(hour - 15)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(isCharging ? AnyShapeStyle(.green) : AnyShapeStyle(.primary.opacity(0.35)))
                    .frame(height: 56 * level)
            }
        }
        .frame(height: 56, alignment: .bottom)
    }
}
