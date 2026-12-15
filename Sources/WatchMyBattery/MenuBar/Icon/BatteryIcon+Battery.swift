import AppKit
import BatteryKit

/// The battery style of the menu bar icon: the pill, its charge, the motions that play across it, and what's cut out
/// of it.
extension BatteryIcon {
    /// The battery: a solid rounded pill with a little terminal, the charge bright and the rest translucent, and the
    /// percentage or a glyph cut out of it.
    func drawBattery(in size: CGSize, palette: Palette, context: CGContext) {
        let accentColor = palette.accent
        let foreground = palette.foreground
        let empty = palette.empty
        let body = CGRect(
            x: 0, y: ((size.height - bodySize.height) / 2).rounded(), width: bodySize.width, height: bodySize.height)
        let bodyPath = NSBezierPath(roundedRect: body, xRadius: bodySize.height * 0.38, yRadius: bodySize.height * 0.38)

        // The terminal: a small half-round nub.
        empty.setFill()
        let terminal = CGRect(
            x: body.maxX + Self.terminalGap, y: body.midY - Self.terminalSize.height / 2,
            width: Self.terminalSize.width, height: Self.terminalSize.height)
        terminalPath(in: terminal).fill()

        // A solid pill: the charge in full colour, the rest translucent.
        // Always show a sliver, so an almost empty battery still reads as a battery.
        let fillWidth = CGFloat(ChargingGlint.fillWidth(bodyWidth: body.width, level: level))
        let fill = CGRect(x: body.minX, y: body.minY, width: fillWidth, height: body.height)
        context.saveGState()
        bodyPath.addClip()
        empty.setFill()
        body.fill()
        // Copied rather than laid over the empty part, so the charge's own brightness shows (it breathes while it's
        // held), and in the shape of the liquid's surface when that's how it moves.
        let charge = chargePath(fill: fill)
        (accentColor ?? foreground).withAlphaComponent(chargeOpacity).setFill()
        context.setBlendMode(.copy)
        charge.fill()
        context.restoreGState()
        if let accentColor { drawLiquidRim(fill: fill, bodyPath: bodyPath, color: accentColor, context: context) }

        if let motion, let animationPhase {
            switch motion {
            case .flow:
                drawGlint(at: animationPhase, body: body, bodyPath: bodyPath, fill: fill, terminal: terminal, color: palette.charge, context: context)
            case .stripes:
                drawStripes(at: animationPhase, body: body, bodyPath: bodyPath, fill: fill, color: palette.charge, context: context)
            case .slowPulse:
                drawEdgeGlow(strength: EdgePulse.strength(at: animationPhase), bodyPath: bodyPath, edge: fill.maxX, color: palette.charge, context: context)
            case .liquid, .calmLiquid, .stillWater, .heartbeat, .breathing:
                break  // The charge's shape, the glyph's size or the charge's brightness: drawn above and below.
            }
        }

        // The percentage or a symbol on top: cut out of the charge, so the menu
        // bar shows through, and solid over the empty part. A glyph that sits
        // across the edge of the charge still reads as one clear shape.
        let solid = palette.solid
        if showsPercentageInside {
            let text = percentageText()
            let size = text.size()
            let origin = CGPoint(x: body.midX - size.width / 2, y: body.midY - size.height / 2 + 0.25)
            // On Low Power Mode's yellow, white or a cut-out barely reads: black digits, as macOS's own battery has them.
            let ink: NSColor? = accent == .lowPower ? .black : nil
            stamp(body: body, charge: charge, solid: solid, ink: ink, context: context) { color in
                let colored = NSMutableAttributedString(attributedString: text)
                colored.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: colored.length))
                colored.draw(at: origin)
            }
        } else if chargeState == .charging {
            let bolt = Self.boltPath(height: body.height + 3, center: CGPoint(x: body.midX, y: body.midY))
            bolt.transform(using: glyphTransform(around: CGPoint(x: body.midX, y: body.midY)))
            stamp(body: body, charge: charge, solid: solid, context: context) { color in
                color.setFill()
                bolt.fill()
            }
        } else if chargeState == .notCharging {
            let plug = Self.plugPath(center: CGPoint(x: body.midX, y: body.midY))
            plug.transform(using: glyphTransform(around: CGPoint(x: body.midX, y: body.midY)))
            stamp(body: body, charge: charge, solid: solid, context: context) { color in
                color.setFill()
                plug.fill()
            }
        }
    }

    /// Draws a glyph twice: punched out of the charge, and in `solid` over the
    /// rest of the pill. `draw` paints the glyph in the colour it's given.
    /// `charge` is the charge's own shape, so a glyph crossing a liquid's rippling edge is cut along that edge,
    /// not a straight line beside it.
    /// `ink`, when given, is drawn over the charge instead of punching the glyph out of it.
    private func stamp(
        body: CGRect, charge: NSBezierPath, solid: NSColor, ink: NSColor? = nil, context: CGContext, draw: (NSColor) -> Void
    ) {
        // Punched out of the charge (and anything outside the pill, where there's nothing to punch).
        context.saveGState()
        let punched = charge.copy() as! NSBezierPath
        punched.appendRect(CGRect(x: 0, y: 0, width: Self.imageHeight * 4, height: body.minY))
        punched.appendRect(CGRect(x: 0, y: body.maxY, width: Self.imageHeight * 4, height: Self.imageHeight - body.maxY))
        punched.addClip()
        if let ink {
            draw(ink)
        } else {
            context.setBlendMode(.destinationOut)
            draw(.black)
        }
        context.restoreGState()

        // Solid over the rest of the pill, so it stands out from the translucent part.
        context.saveGState()
        NSBezierPath(rect: body).addClip()
        let rest = NSBezierPath(rect: body)
        rest.append(charge)
        rest.windingRule = .evenOdd
        rest.addClip()
        context.setBlendMode(.copy)
        draw(solid)
        context.restoreGState()
    }

    /// Charge flowing in: a soft swell of colour leaves the edge of the charge,
    /// rolls through the empty part of the pill to the terminal, and fades as
    /// it gets there, which gives the terminal a little flash. It only ever
    /// adds the icon's own colour over the translucent part, so it looks the
    /// same in a template icon and a coloured one, on any menu bar. Where it
    /// is in each frame comes from ``ChargingGlint``, which also picks the frames.
    private func drawGlint(
        at phase: Double, body: CGRect, bodyPath: NSBezierPath, fill: CGRect, terminal: CGRect, color: NSColor,
        context: CGContext
    ) {
        let glint = ChargingGlint.frame(at: phase, bodyWidth: body.width, level: level, target: chargeTarget)
        let strength = CGFloat(glint.strength)
        let empty = CGRect(x: fill.maxX, y: body.minY, width: max(body.maxX - fill.maxX, 0), height: body.height)
        let width = CGFloat(glint.width)
        let center = body.minX + CGFloat(glint.center)
        let rgb = color.usingColorSpace(.deviceRGB) ?? color
        let space = CGColorSpaceCreateDeviceRGB()

        if empty.width > 0.5,
            let swell = CGGradient(
                colorsSpace: space,
                colors: [0, 0.75, 1, 0.75, 0].map { rgb.withAlphaComponent($0 * motionPeak * strength).cgColor } as CFArray,
                locations: [0, 0.25, 0.5, 0.75, 1])
        {
            context.saveGState()
            bodyPath.addClip()
            context.clip(to: empty)
            context.drawLinearGradient(
                swell, start: CGPoint(x: center - width / 2, y: 0), end: CGPoint(x: center + width / 2, y: 0), options: [])
            context.restoreGState()
        }

        // The end lights up as the swell arrives: the terminal when charging to full, or a soft line at the target,
        // where macOS will hold the charge.
        let flash = CGFloat(glint.flash)
        if flash > 0 {
            if chargeTarget >= 1 {
                rgb.withAlphaComponent(0.6 * flash).setFill()
                terminalPath(in: terminal).fill()
            } else {
                let x = body.minX + CGFloat(ChargingGlint.targetPosition(bodyWidth: body.width, target: chargeTarget))
                context.saveGState()
                bodyPath.addClip()
                if let glow = CGGradient(
                    colorsSpace: space, colors: [0, 1, 0].map { rgb.withAlphaComponent($0 * 0.7 * flash).cgColor } as CFArray,
                    locations: [0, 0.5, 1])
                {
                    context.drawLinearGradient(glow, start: CGPoint(x: x - 2.5, y: 0), end: CGPoint(x: x + 2.5, y: 0), options: [])
                }
                context.restoreGState()
            }
        }
    }

    /// The charge's shape: a rectangle, or, when it moves like a liquid, one whose edge is the liquid's surface.
    private func chargePath(fill: CGRect) -> NSBezierPath {
        guard let surface = liquidSurface(fill: fill) else { return NSBezierPath(rect: fill) }
        let path = NSBezierPath()
        path.move(to: CGPoint(x: fill.minX, y: fill.minY))
        surface.forEach { path.line(to: $0) }
        path.line(to: CGPoint(x: fill.minX, y: fill.maxY))
        path.close()
        return path
    }

    /// The liquid's surface, from the bottom of the charge to the top, a quarter point at a time (smooth at any size
    /// the menu bar uses); `nil` when the charge isn't moving like a liquid.
    private func liquidSurface(fill: CGRect) -> [CGPoint]? {
        guard let motion, let phase = animationPhase, fill.width > 0 else { return nil }
        let lean: (Double) -> Double
        switch motion {
        case .liquid: lean = { LiquidSurface.charging(y: $0, phase: phase) }
        case .calmLiquid: lean = { LiquidSurface.calm(y: $0, phase: phase) }
        case .stillWater: lean = { LiquidSurface.still(y: $0, height: Double(fill.height), phase: phase) }
        default: return nil
        }
        return stride(from: 0.0, through: Double(fill.height), by: 0.25).map { y in
            CGPoint(x: fill.maxX + CGFloat(lean(y)), y: fill.minY + CGFloat(y))
        }
    }

    /// A soft, bright line along a coloured liquid's surface, as light catches it: what makes it read as liquid
    /// rather than a ragged edge.
    private func drawLiquidRim(fill: CGRect, bodyPath: NSBezierPath, color: NSColor, context: CGContext) {
        guard let surface = liquidSurface(fill: fill), let first = surface.first else { return }
        let rim = NSBezierPath()
        rim.move(to: first)
        surface.dropFirst().forEach { rim.line(to: $0) }
        rim.lineWidth = 1
        context.saveGState()
        bodyPath.addClip()
        (color.blended(withFraction: 0.55, of: .white) ?? color).withAlphaComponent(0.9).setStroke()
        rim.stroke()
        context.restoreGState()
    }

    /// Fine diagonal stripes gliding through the part still to charge, up to where it's charging to: the classic Mac
    /// progress bar, in the charge's colour.
    private func drawStripes(at phase: Double, body: CGRect, bodyPath: NSBezierPath, fill: CGRect, color: NSColor, context: CGContext) {
        let end = body.minX + CGFloat(ChargingGlint.targetPosition(bodyWidth: body.width, target: chargeTarget))
        guard end > fill.maxX else { return }
        context.saveGState()
        bodyPath.addClip()
        context.clip(to: CGRect(x: fill.maxX, y: body.minY, width: end - fill.maxX, height: body.height))
        color.withAlphaComponent(motionPeak * 0.75).setStroke()
        let stripes = NSBezierPath()
        stripes.lineWidth = 1.6
        var x = body.minX - body.height - CGFloat(Stripes.spacing) + CGFloat(Stripes.offset(at: phase))
        while x < body.maxX + body.height {
            stripes.move(to: CGPoint(x: x, y: body.minY))
            stripes.line(to: CGPoint(x: x + body.height, y: body.maxY))
            x += CGFloat(Stripes.spacing)
        }
        stripes.stroke()
        context.restoreGState()
    }

    /// A soft glow at the edge of the charge, `strength` 0–1.
    private func drawEdgeGlow(strength: Double, bodyPath: NSBezierPath, edge: CGFloat, color: NSColor, context: CGContext) {
        let strength = CGFloat(strength)
        let rgb = color.usingColorSpace(.deviceRGB) ?? color
        guard strength > 0.01,
            let glow = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [0, 1, 0].map { rgb.withAlphaComponent($0 * 0.85 * strength).cgColor } as CFArray, locations: [0, 0.5, 1])
        else { return }
        let reach = 2.5 + 1.5 * strength
        context.saveGState()
        bodyPath.addClip()
        context.drawLinearGradient(glow, start: CGPoint(x: edge - reach, y: 0), end: CGPoint(x: edge + reach, y: 0), options: [])
        context.restoreGState()
    }

    private func percentageText() -> NSAttributedString {
        let font = percentage >= 100 ? Self.smallDigits : Self.digits
        return NSAttributedString(string: "\(percentage)", attributes: [.font: font, .foregroundColor: NSColor.black])
    }

    /// Made once: building a font with monospaced digits goes through font descriptors, on every frame otherwise.
    private static let digits = NSFont.systemFont(ofSize: 10.5, weight: .semibold).monospacedDigits
    /// "100" needs a size smaller to fit.
    private static let smallDigits = NSFont.systemFont(ofSize: 9, weight: .semibold).monospacedDigits

    private func terminalPath(in rect: CGRect) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.appendArc(
            withCenter: CGPoint(x: rect.minX, y: rect.midY), radius: rect.height / 2, startAngle: -90, endAngle: 90)
        path.close()
        return path
    }
}
