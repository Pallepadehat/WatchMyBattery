import AppKit
import BatteryKit
import Observation

/// The battery in the menu bar, and the panel it opens.
///
/// Left click opens the panel, like the built-in battery menu. Right click
/// (or Control-click) shows a small menu with Settings and Quit.
final class StatusItemController: NSObject {
    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var panel = BatteryPanelController(model: model, statusItem: statusItem)
    private var drawnIcon: BatteryIcon?
    private var drawnTitle: NSAttributedString?
    /// The icon as the battery and settings would have it, before any animation.
    private var currentIcon: BatteryIcon?
    private let chargingAnimator = ChargingAnimator()
    /// Nobody can see the menu bar: the displays are asleep, or another user is logged in.
    private var isOutOfSight = false
    /// Nobody has touched the Mac for a while (``awayAfter``): nobody is watching the menu bar, so it holds still.
    private var isAway = false
    private var awayCheck: Timer?
    private var workspaceTokens: [any NSObjectProtocol] = []
    /// Icons already drawn, so each sweep of the charging glint reuses its frames instead of drawing them again.
    private var images: [BatteryIcon: NSImage] = [:]

    init(model: AppModel) {
        self.model = model
        super.init()
        // An isolated run keeps its own position, so it doesn't move the real app's icon.
        statusItem.autosaveName = LaunchOptions.isIsolated ? "WatchMyBatteryIsolatedStatusItem" : "WatchMyBatteryStatusItem"
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(buttonPressed(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.imagePosition = .imageRight
            button.imageHugsTitle = true
        }
        chargingAnimator.onFrame = { [weak self] phase in self?.drawIcon(phase: phase) }
        watchVisibility()
        observeChanges()
    }

    func showPanel() {
        panel.show()
    }

    func togglePanel() {
        panel.toggle()
    }

    /// The icon's frame on screen.
    var iconFrame: CGRect? {
        guard let button = statusItem.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    @objc private func buttonPressed(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            panel.close()
            showMenu()
        } else {
            panel.toggle()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        if model.updater.canCheckForUpdates {
            menu.addItem(withTitle: String(localized: "Check for Updates…"), action: #selector(checkForUpdates), keyEquivalent: "")
                .target = self
        }
        menu.addItem(.separator())
        let coffee = menu.addItem(withTitle: String(localized: "Buy Me a Coffee…"), action: #selector(buyMeACoffee), keyEquivalent: "")
        coffee.target = self
        coffee.image = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: nil)
        #if DEBUG
            // For working on the tour: Debug builds only, and not translated, as nobody else sees it.
            menu.addItem(.separator())
            menu.addItem(withTitle: "Reset Welcome Tour", action: #selector(resetOnboarding), keyEquivalent: "").target = self
        #endif
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit WatchMyBattery"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        // Detach it again, so the next left click goes to the panel.
        statusItem.menu = nil
    }

    @objc private func openSettings() { model.openSettings() }
    #if DEBUG
        @objc private func resetOnboarding() { model.resetOnboarding() }
    #endif
    @objc private func buyMeACoffee() { NSWorkspace.shared.open(SupportCard.url) }
    @objc private func checkForUpdates() {
        model.openSettings(.updates)
        model.updater.checkNow()
    }

    // MARK: - Keeping the icon current

    /// Redraws whenever the battery or the settings it depends on change.
    /// Observation tells us when something read here changed; the icon is
    /// compared with the one on screen, so it's redrawn only when it looks
    /// different.
    private func observeChanges() {
        withObservationTracking {
            updateButton()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeChanges() }
        }
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        let settings = model.settings
        let snapshot = model.battery.snapshot
        let label = settings.effectiveMenuBarLabel
        // The power draw is the one thing read on a timer: only while it's shown, and someone could see it.
        model.powerDraw.setActive(label == .powerDraw && !isOutOfSight)

        let item = MenuBarItem(snapshot: snapshot, settings: settings, watts: model.powerDraw.watts)
        let motion = Self.motion(for: snapshot, icon: item.icon, settings: settings)
        var icon = item.icon
        icon.motion = motion
        currentIcon = icon
        updateAnimation(motion)
        if !chargingAnimator.isRunning { drawIcon(phase: nil) }

        let title = Self.title(for: item)
        if title != drawnTitle {
            button.attributedTitle = title
            button.imagePosition = item.leadsWithIcon ? .imageLeft : .imageRight
            drawnTitle = title
        }
    }

    /// The text beside the icon, spaced from it.
    private static func title(for item: MenuBarItem) -> NSAttributedString {
        guard let text = item.text else { return NSAttributedString() }
        var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.menuBarFont(ofSize: 0).monospacedDigits]
        if item.showsTextAsLow { attributes[.foregroundColor] = NSColor.systemRed }
        let spaced = item.icon.isEmpty ? text : item.leadsWithIcon ? " " + text : text + " "
        return NSAttributedString(string: spaced, attributes: attributes)
    }
}

// MARK: - Charging animation

extension StatusItemController {
    /// Draws the current icon, at the animation's phase. The icon is compared
    /// with the one on screen, so nothing is redrawn for nothing.
    fileprivate func drawIcon(phase: Double?) {
        guard let button = statusItem.button, var icon = currentIcon else { return }
        icon.animationPhase = phase
        // Resting between cycles, it's the still icon, whatever the motion: drawn and cached once.
        if phase == nil { icon.motion = nil }
        guard icon != drawnIcon else { return }
        button.image = icon.isEmpty ? nil : image(for: icon)
        if icon.percentage != drawnIcon?.percentage || icon.chargeState != drawnIcon?.chargeState {
            button.setAccessibilityLabel(icon.accessibilityLabel)
        }
        drawnIcon = icon
    }

    /// The icon's image, made once and then reused.
    ///
    /// A sweep of the glint is the same couple of dozen frames every few
    /// seconds, so after the first sweep no image is made again until the
    /// level changes. The cache holds a few sweeps' worth and starts over
    /// when it's full, which also drops frames of levels long gone. The
    /// images draw themselves when shown, so a coloured icon still picks
    /// black or white for whichever menu bar it's drawn in. (Don't watch the
    /// button's appearance to throw them away: AppKit changes it for every
    /// menu bar it snapshots the icon for, on every frame.)
    private func image(for icon: BatteryIcon) -> NSImage {
        if let image = images[icon] { return image }
        if images.count >= Self.cachedImages { images.removeAll(keepingCapacity: true) }
        let image = icon.image()
        images[icon] = image
        return image
    }

    private static let cachedImages = 64

    /// How the icon should move, in the styles chosen in Settings, or `nil` when the animation is off, in Low Power
    /// Mode, or for text only, which has no battery to animate.
    fileprivate static func motion(for snapshot: BatterySnapshot, icon: BatteryIcon, settings: AppSettings) -> MenuBarMotion? {
        guard settings.showsChargingAnimation, icon.style != .textOnly, !snapshot.isLowPowerModeOn else { return nil }
        return MenuBarMotion(
            snapshot: snapshot, charging: settings.chargingMotion, trickle: settings.trickleMotion, holding: settings.holdingMotion)
    }

    /// Runs the animation only when it's wanted and someone could see it.
    ///
    /// Every frame costs AppKit around ten milliseconds of CPU, as it redraws the status item and snapshots it for each
    /// menu bar, so an animation that plays all day (plugged in at a charge limit, say) kept the Mac measurably busy.
    /// It plays while someone is using the Mac, and holds still once nobody has for a minute.
    fileprivate func updateAnimation(_ motion: MenuBarMotion?) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let wanted = motion != nil && !reduceMotion && !isOutOfSight
        watchForAway(wanted)
        if let motion, wanted, !isAway {
            chargingAnimator.start(motion)
        } else {
            chargingAnimator.stop()
        }
    }

    /// No keyboard, mouse or trackpad for this long, and the animation holds still.
    static let awayAfter: TimeInterval = 60
    /// How often it looks, while it plays and while it's away: back within a couple of seconds of a touch.
    private static let checkWhilePlaying: TimeInterval = 15
    private static let checkWhileAway: TimeInterval = 2

    /// Looks every so often whether anyone is at the Mac, only while there's an animation to play.
    private func watchForAway(_ wanted: Bool) {
        guard wanted else {
            awayCheck?.invalidate()
            awayCheck = nil
            isAway = false
            return
        }
        // Starting to watch: whether anyone is here now, so a Mac nobody's at doesn't start animating at all.
        if awayCheck == nil { isAway = Self.secondsSinceInput() >= Self.awayAfter }
        let interval = isAway ? Self.checkWhileAway : Self.checkWhilePlaying
        if let awayCheck, awayCheck.isValid, awayCheck.timeInterval == interval { return }
        awayCheck?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAway() }
        }
        timer.tolerance = interval / 2
        RunLoop.main.add(timer, forMode: .common)
        awayCheck = timer
    }

    private func checkAway() {
        let away = Self.secondsSinceInput() >= Self.awayAfter
        guard away != isAway else { return }
        isAway = away
        updateButton()
    }

    /// Seconds since the last key press, click, scroll or mouse movement, from anything (Universal Control too).
    private static func secondsSinceInput() -> TimeInterval {
        if LaunchOptions.pretendsPresent { return 0 }
        if LaunchOptions.pretendsAway { return .infinity }
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    /// Pauses the animation while the displays sleep or another user has the
    /// screen, and follows the Reduce Motion setting as it changes.
    fileprivate func watchVisibility() {
        let center = NSWorkspace.shared.notificationCenter
        let hidden: [Notification.Name] = [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification]
        let shown: [Notification.Name] = [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification]
        for (names, outOfSight) in [(hidden, true), (shown, false)] {
            for name in names {
                workspaceTokens.append(
                    center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated {
                            self?.isOutOfSight = outOfSight
                            self?.updateButton()
                        }
                    })
            }
        }
        workspaceTokens.append(
            center.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.updateButton() }
            })
    }
}

extension NSFont {
    var monospacedDigits: NSFont {
        let descriptor = fontDescriptor.addingAttributes([
            .featureSettings: [
                [
                    NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                    NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
                ]
            ]
        ])
        return NSFont(descriptor: descriptor, size: pointSize) ?? self
    }
}
