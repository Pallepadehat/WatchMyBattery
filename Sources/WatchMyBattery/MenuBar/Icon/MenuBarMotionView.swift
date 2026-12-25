import AppKit
import BatteryKit
import QuartzCore

/// Plays the menu bar icon's motion (``MenuBarMotion``): the frames of one cycle, then its rest, over and over.
///
/// It sits over the status item's image, in a layer of its own, and hands Core Animation the whole cycle at once. The
/// app then sleeps while the icon moves. Giving the button a new image for every frame instead made AppKit measure the
/// status item, draw it, and draw it again into a bitmap for each menu bar: about ten milliseconds a frame, 3 to 5% of a
/// core for as long as the Mac was plugged in.
///
/// The owner stops it whenever nobody could see it (displays asleep, another user logged in, nobody at the Mac for a
/// minute) or it isn't wanted (Reduce Motion, Low Power Mode, the setting turned off).
final class MenuBarMotionView: NSView {
    /// What's playing, to leave it alone until it would look different.
    private struct Playing: Equatable {
        var icon: BatteryIcon
        var isDark: Bool
        var scale: CGFloat
    }

    /// Holds the frames. Not the view's own layer: AppKit keeps what a view draws in a layer inside that one, which
    /// would show through the frames.
    private let frames = CALayer()
    private var icon: BatteryIcon?
    private var playing: Playing?
    /// When the cycle playing started, so a new level carries on from where the last one was.
    private var startedAt: CFTimeInterval = 0
    /// The still icon for a dark (`true`) and a light menu bar, made when they're first needed.
    private var stills: [Bool: CGImage] = [:]
    private var needsSettling = false
    /// How much larger than in the menu bar it's drawn.
    private let magnification: CGFloat

    private static let animationKey = "motion"

    init(magnification: CGFloat = 1) {
        self.magnification = magnification
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        // The icon stays at the end of the button as the text before it changes width.
        autoresizingMask = .minXMargin
        frames.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(frames)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    /// Starts playing `icon`'s motion in `frame`, or carries on if it already is.
    func play(_ icon: BatteryIcon, in frame: CGRect) {
        if frame != self.frame { self.frame = frame }
        frames.frame = bounds
        if icon != self.icon {
            self.icon = icon
            stills = [:]
        }
        isHidden = false
        update()
    }

    func stop() {
        guard icon != nil else { return }
        icon = nil
        playing = nil
        stills = [:]
        isHidden = true
        frames.removeAnimation(forKey: Self.animationKey)
        frames.contents = nil
    }

    /// SwiftUI sizes it after it starts playing (in the setup).
    override func layout() {
        super.layout()
        frames.frame = bounds
    }

    /// Clicks go to the button.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The menu bar turned light or dark, or AppKit is taking a picture of the button for another menu bar (on another
    /// display, say), for which it changes the appearance and puts it back. The picture has the still icon, so that
    /// follows right away; the frames wait to see what it settles on.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard icon != nil else { return }
        frames.contents = still(isDark: isDark)
        guard !needsSettling else { return }
        needsSettling = true
        Task { [weak self] in
            self?.needsSettling = false
            self?.update()
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        stills = [:]
        update()
    }

    // MARK: - Playing

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    private var scale: CGFloat { (window?.backingScaleFactor ?? 2) * magnification }

    private func update() {
        guard let icon, let motion = icon.motion else { return }
        let next = Playing(icon: icon, isDark: isDark, scale: scale)
        guard next != playing, let still = still(isDark: next.isDark) else { return }
        let cycle = motion.cycle
        let images = cycle.phases.compactMap { phase in
            var frame = icon
            frame.animationPhase = phase
            return frame.bitmap(isDark: next.isDark, scale: next.scale)
        }
        // A motion that takes as long carries on in step; another one starts from its beginning.
        if playing?.icon.motion?.cycle.duration != cycle.duration { startedAt = CACurrentMediaTime() }
        playing = next
        frames.contentsScale = next.scale
        frames.contents = still
        frames.add(Self.animation(of: cycle, images: images, still: still, startedAt: startedAt), forKey: Self.animationKey)
    }

    private static func animation(of cycle: MotionCycle, images: [CGImage], still: CGImage, startedAt: CFTimeInterval) -> CAAnimation {
        let animation = CAKeyframeAnimation(keyPath: "contents")
        // Each frame holds until the next one's time, the still icon through the rest.
        animation.calculationMode = .discrete
        animation.values = cycle.rest > 0 ? images + [still] : images
        animation.keyTimes = cycle.keyTimes.map { NSNumber(value: $0) }
        animation.duration = cycle.duration
        animation.repeatCount = .infinity
        animation.beginTime = startedAt
        return animation
    }

    private func still(isDark: Bool) -> CGImage? {
        if let still = stills[isDark] { return still }
        let still = icon?.still.bitmap(isDark: isDark, scale: scale)
        stills[isDark] = still
        return still
    }
}
