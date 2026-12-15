import BatteryKit
import SwiftUI

/// Green while there's charge to spare or it's charging, orange getting low, red when low: like the iPhone's battery widget.
enum AccessoryColor {
    static let green = Color(red: 0.2, green: 0.78, blue: 0.35)
    static let orange = Color(red: 1, green: 0.62, blue: 0.04)
    static let red = Color(red: 0.95, green: 0.27, blue: 0.23)

    static func of(_ part: Accessory.Part) -> Color {
        if part.isCharging { return green }
        if part.percentage <= Accessory.Part.lowPercentage { return red }
        if part.percentage <= 30 { return orange }
        return green
    }
}

/// A ring that fills up with a battery's level: a sweep of colour that
/// deepens towards its end, and, while charging, a soft glow that breathes.
struct LevelRing: View {
    /// 0–1. Animatable, so the ring can fill up as the card appears.
    let level: Double
    let color: Color
    let lineWidth: CGFloat
    var isCharging = false
    /// Tint the inside of the ring, for the card's larger rings.
    var fillsCenter = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if fillsCenter {
                Circle()
                    .fill(color.opacity(0.08))
                    .padding(lineWidth)
            }
            Circle()
                .stroke(.primary.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(level, 0.001))
                .stroke(
                    AngularGradient(
                        colors: [color.opacity(0.62), color], center: .center, startAngle: .degrees(0),
                        endAngle: .degrees(max(360 * level, 1))),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .modifier(RingGlow(color: color, isOn: isCharging && !reduceMotion, radius: lineWidth * 0.9))
        }
        .padding(lineWidth / 2)
    }
}

/// A glow around a charging ring that swells and fades, slowly.
private struct RingGlow: ViewModifier {
    let color: Color
    let isOn: Bool
    let radius: CGFloat

    func body(content: Content) -> some View {
        if isOn {
            content.phaseAnimator([false, true]) { view, bright in
                view.shadow(color: color.opacity(bright ? 0.65 : 0.15), radius: bright ? radius * 1.6 : radius * 0.6)
            } animation: { _ in
                .easeInOut(duration: 1.6)
            }
        } else {
            content
        }
    }
}
