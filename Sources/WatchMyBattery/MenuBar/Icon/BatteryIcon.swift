import AppKit
import BatteryKit

/// Draws the battery that sits in the menu bar, in one of its styles.
///
/// The battery looks like the built-in one: a solid rounded pill with a little
/// terminal, bright as far as the battery is charged and translucent beyond,
/// with a bolt cut out of it while charging. It can also print the percentage
/// inside, cut out the same way, so it stays readable on any wallpaper. The
/// battery itself is drawn in `BatteryIcon+Battery.swift`, the ring in
/// `BatteryIcon+Ring.swift`.
struct BatteryIcon: Hashable {
    var style: MenuBarIconStyle
    var level: Double
    var percentage: Int
    var chargeState: BatterySnapshot.ChargeState
    var showsPercentageInside: Bool
    var usesColor: Bool
    var isLowPowerModeOn: Bool
    /// The level macOS charges to, 0–1: where the charging glint comes to rest.
    var chargeTarget: Double
    /// How the icon moves (chosen in Settings), and where in its cycle it is, 0–1 (see ``MenuBarMotionView``). A still
    /// icon has neither.
    var motion: MenuBarMotion?
    var animationPhase: Double?
    /// Draw for a dark (`true`) or light menu bar, instead of the one being drawn into.
    /// For previews, like the samples in Settings, which aren't drawn into a menu bar at all.
    var drawsForDarkBar: Bool?

    init(
        snapshot: BatterySnapshot, style: MenuBarIconStyle = .battery, showsPercentageInside: Bool = false, usesColor: Bool,
        drawsForDarkBar: Bool? = nil
    ) {
        self.style = style
        self.drawsForDarkBar = drawsForDarkBar
        level = snapshot.level
        percentage = snapshot.percentage
        chargeState = snapshot.chargeState
        // Only the battery has room for it.
        self.showsPercentageInside = style == .battery && showsPercentageInside
        self.usesColor = usesColor
        isLowPowerModeOn = snapshot.isLowPowerModeOn
        chargeTarget = Double(snapshot.chargeTarget) / 100
    }

    /// At or below this, the battery counts as low.
    static let lowPercentage = 20

    // MARK: - Geometry (points)

    /// The width of the battery's body, which the charging glint sweeps across.
    static let bodyWidth: CGFloat = 23
    var bodySize: CGSize { CGSize(width: Self.bodyWidth, height: 12) }
    static let terminalSize = CGSize(width: 1.5, height: 4)
    static let terminalGap: CGFloat = 1
    static let imageHeight: CGFloat = 16
    /// Text only has room for a glyph beside the text, nothing more.
    static let glyphWidth: CGFloat = 9

    /// How wide the image is, for each style.
    private var imageWidth: CGFloat {
        switch style {
        case .battery: ceil(bodySize.width + Self.terminalGap + Self.terminalSize.width)
        case .ring: Self.ringSize
        case .textOnly: hasStateGlyph ? Self.glyphWidth : 0
        }
    }

    /// Text only, with nothing to add to the text: no image at all.
    var isEmpty: Bool { imageWidth == 0 }

    /// Charging shows a bolt, and holding its charge a plug.
    var hasStateGlyph: Bool { chargeState == .charging || chargeState == .notCharging }

    // MARK: - Colours

    enum Accent {
        case none, charging, lowPower, low
    }

    var accent: Accent {
        guard usesColor else { return .none }
        if chargeState == .charging { return .charging }
        if isLowPowerModeOn { return .lowPower }
        if chargeState == .discharging && percentage <= Self.lowPercentage { return .low }
        return .none
    }

    static func color(for accent: Accent) -> NSColor? {
        switch accent {
        case .none: nil
        case .charging: .systemGreen
        case .lowPower: .systemYellow
        case .low: .systemRed
        }
    }

    // MARK: - Drawing

    /// A monochrome icon is a template image, so the menu bar tints it for
    /// light and dark wallpapers itself. A coloured one draws its own outline
    /// in the label colour, which resolves against the menu bar's appearance.
    func image() -> NSImage {
        let size = CGSize(width: max(imageWidth, 1), height: Self.imageHeight)
        let accentColor = Self.color(for: accent)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let palette = Palette(accent: accentColor, drawsForDarkBar: drawsForDarkBar)
            switch style {
            case .battery: drawBattery(in: size, palette: palette, context: context)
            case .ring: drawRing(in: size, palette: palette, context: context)
            case .textOnly: drawStateGlyph(in: size, palette: palette)
            }
            return true
        }
        image.isTemplate = accentColor == nil
        image.accessibilityDescription = accessibilityLabel
        return image
    }

    /// The icon at rest.
    var still: BatteryIcon {
        var icon = self
        icon.motion = nil
        icon.animationPhase = nil
        return icon
    }

    /// The icon as pixels, for a dark or light menu bar: a frame for ``MenuBarMotionView``. It looks as it does when the
    /// status item draws it, a monochrome one tinted the same way.
    func bitmap(isDark: Bool, scale: CGFloat) -> CGImage? {
        var icon = self
        icon.drawsForDarkBar = isDark
        let image = icon.image()
        let bounds = CGRect(origin: .zero, size: image.size)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: Int((bounds.width * scale).rounded(.up)), height: Int((bounds.height * scale).rounded(.up)),
                bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            // The system colours have shades of their own in the menu bar.
            let appearance = NSAppearance(named: isDark ? .vibrantDark : .vibrantLight)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        appearance.performAsCurrentDrawingAppearance {
            image.draw(in: bounds)
            if image.isTemplate {
                context.setBlendMode(.sourceIn)
                context.setFillColor(NSColor.labelColor.cgColor)
                context.fill(bounds)
            }
        }
        return context.makeImage()
    }

    /// The colours one image is drawn in.
    struct Palette {
        /// The state's colour, or `nil` for a monochrome (template) icon.
        let accent: NSColor?
        /// The outline and anything not in the accent: black in a template, which the menu bar tints itself; in a
        /// coloured icon, white or black for the menu bar it's drawn in.
        let foreground: NSColor

        init(accent: NSColor?, drawsForDarkBar: Bool?) {
            self.accent = accent
            let isDarkBar = drawsForDarkBar ?? (NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
            foreground = accent == nil || !isDarkBar ? .black : .white
        }

        /// The charge: the accent, or the foreground when there's none.
        var charge: NSColor { accent ?? foreground }
        /// The drained part, translucent like the built-in icon's.
        var empty: NSColor { foreground.withAlphaComponent(BatteryIcon.emptyOpacity) }
        /// A glyph over the drained part, where it should stand out.
        var solid: NSColor { accent == nil ? .black : foreground }
    }

    // MARK: - Shared by every style

    /// How strongly light that moves through the empty part shows at its brightest. Softer in a monochrome icon, where
    /// it's the icon's own black or white, and at full strength would look like charge: 35% would read as 90%.
    var motionPeak: CGFloat { accent == .none ? 0.45 : 0.75 }

    /// How bright the charge is: full, or a little dimmed while it breathes (plugged in, holding its charge).
    var chargeOpacity: CGFloat {
        guard motion == .breathing, let animationPhase else { return 1 }
        return CGFloat(1 - Breathing.depth * Breathing.dimming(at: animationPhase))
    }

    /// How strongly the drained part of the pill shows, like the built-in icon.
    static let emptyOpacity: CGFloat = 0.4

    /// The glyph's size: it swells with each beat of the heartbeat, and is otherwise as drawn.
    func glyphTransform(around center: CGPoint) -> AffineTransform {
        guard motion == .heartbeat, let animationPhase else { return AffineTransform() }
        let scale = 1 + Heartbeat.swell(at: animationPhase)
        var transform = AffineTransform(translationByX: center.x, byY: center.y)
        transform.scale(scale)
        transform.translate(x: -center.x, y: -center.y)
        return transform
    }

    // MARK: - Glyphs

    /// A lightning bolt `height` points tall.
    static func boltPath(height: CGFloat, center: CGPoint) -> NSBezierPath {
        let width = height * 0.6
        let x = center.x - width / 2
        let y = center.y - height / 2
        let points: [(CGFloat, CGFloat)] = [
            (0.62, 1), (0.08, 0.42), (0.47, 0.42), (0.38, 0), (0.92, 0.58), (0.53, 0.58),
        ]
        let path = NSBezierPath()
        for (index, point) in points.enumerated() {
            let p = CGPoint(x: x + point.0 * width, y: y + point.1 * height)
            index == 0 ? path.move(to: p) : path.line(to: p)
        }
        path.close()
        return path
    }

    /// A plug: plugged in, but holding its charge.
    static func plugPath(center: CGPoint) -> NSBezierPath {
        let path = NSBezierPath(
            roundedRect: CGRect(x: center.x - 3, y: center.y - 2.5, width: 6, height: 4.5), xRadius: 1.5, yRadius: 1.5)
        path.append(NSBezierPath(rect: CGRect(x: center.x - 2, y: center.y + 2, width: 1, height: 2.5)))
        path.append(NSBezierPath(rect: CGRect(x: center.x + 1, y: center.y + 2, width: 1, height: 2.5)))
        path.append(NSBezierPath(rect: CGRect(x: center.x - 0.75, y: center.y - 4.5, width: 1.5, height: 2.5)))
        return path
    }

    /// Text only: next to the text, a bolt while charging, a plug while holding the charge, in the state's colour.
    func drawStateGlyph(in size: CGSize, palette: Palette) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        palette.charge.setFill()
        switch chargeState {
        case .charging: Self.boltPath(height: 12, center: center).fill()
        case .notCharging: Self.plugPath(center: center).fill()
        case .charged, .discharging: break
        }
    }

    // MARK: - Accessibility

    var accessibilityLabel: String {
        let state: String =
            switch chargeState {
            case .charging: String(localized: "charging")
            case .charged: String(localized: "fully charged")
            case .notCharging: String(localized: "not charging")
            case .discharging: String(localized: "on battery")
            }
        let level = PercentFormat.level(percentage)
        return String(localized: "Battery \(level), \(state)")
    }
}
