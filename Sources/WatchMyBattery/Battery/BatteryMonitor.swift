import AppKit
import BatteryKit
import Observation

/// Keeps ``snapshot`` up to date with the battery.
///
/// macOS notifies us when anything changes, so this costs nothing while the
/// battery sits still. Low Power Mode and waking from sleep are watched too,
/// as power source notifications don't cover them.
///
/// The time left in ``snapshot`` is WatchMyBattery's own (see ``Estimate``):
/// on battery, the likely time from the forecast, and while charging, the time
/// to the target from the charge curve. Everything that shows a time (the
/// panel, the menu bar, the widgets, Shortcuts, notifications) shows that one,
/// so they all agree. ``rawSnapshot`` keeps macOS's own, which the estimates
/// start from.
@Observable
final class BatteryMonitor {
    /// The battery, with WatchMyBattery's own time left when it has one.
    private(set) var snapshot = PowerSourceReader.read()
    /// The battery as macOS reports it, its time left included.
    private(set) var rawSnapshot = PowerSourceReader.read()
    /// The estimates behind ``snapshot``'s time left, from the last time the battery changed.
    private(set) var estimate = Estimate()
    /// Condition, maximum capacity and cycle count; `nil` until first read, or on Macs without a battery.
    private(set) var health: BatteryHealth?
    /// Temperature, voltage and current: read only while the panel is open.
    private(set) var readings: BatteryReadings?
    /// The charger, while one is connected. Read with the power source, which macOS announces whenever it changes.
    private(set) var adapter: PowerAdapter?

    /// The charge limit macOS holds the battery to, when one is set (see ``ChargeLimit``).
    var chargeLimit: Int? {
        didSet { if chargeLimit != oldValue { refresh() } }
    }

    /// Works out the estimates for a reading from macOS (set up by ``AppModel``, which has the history they need).
    @ObservationIgnored var estimator: (BatterySnapshot) -> Estimate = { _ in Estimate() }

    /// Told about a new reading before its estimates are worked out, for the history they start from to have it.
    /// Without it, every new percent came out twice: once with a time that didn't know about it, then again with the
    /// right one, and the panel and the menu bar redrew for both.
    @ObservationIgnored var willEstimate: (BatterySnapshot) -> Void = { _ in }

    /// What WatchMyBattery works out about the time left.
    struct Estimate: Equatable {
        /// On battery: where the level is headed, and how long it should last.
        var forecast: BatteryForecast?
        /// Charging: how long until it reaches its target, and where it slows down.
        var charge: ChargeEstimate?
        /// The times shown are these, rather than macOS's (Settings › Panel › Smarter Time Left).
        var replacesTime = true

        /// The time to show: the likely time left, or the time to the target, to the minute; `nil` for macOS's own.
        var time: TimeInterval? {
            guard replacesTime else { return nil }
            let time = forecast?.timeLeft.likely ?? charge?.toTarget
            return time.map { max(($0 / 60).rounded(), 1) * 60 }
        }
    }

    @ObservationIgnored private let readingsReader = BatteryReadingsReader()

    @ObservationIgnored private var healthReadAt: Date?
    @ObservationIgnored private var isReadingHealth = false
    /// Health changes over months, so a few hours between readings is plenty.
    private static let healthMaxAge: TimeInterval = 6 * 3600

    @ObservationIgnored private var observer: PowerSourceObserver?
    @ObservationIgnored private var notificationTokens: [any NSObjectProtocol] = []

    func start() {
        guard observer == nil else { return }
        let observer = PowerSourceObserver { [weak self] in self?.refresh() }
        observer.start()
        self.observer = observer

        let onNotification: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        notificationTokens = [
            NotificationCenter.default.addObserver(
                forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main, using: onNotification),
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: onNotification),
        ]
        refresh()
    }

    func refresh() {
        var next = PowerSourceReader.read().limited(to: chargeLimit)
        var nextAdapter = next.isPluggedIn && next.hasBattery ? PowerAdapterReader.read() : nil
        // `--pretend-charging` shows the battery charging, to see the charging animation on a full battery.
        if LaunchOptions.pretendsCharging {
            next = BatterySnapshot(
                percentage: 62, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 48 * 60,
                isLowPowerModeOn: next.isLowPowerModeOn)
            nextAdapter = PowerAdapter(watts: 70, name: "70W USB-C Power Adapter")
        } else if LaunchOptions.pretendsHolding {
            next = BatterySnapshot(
                percentage: 80, powerSource: .powerAdapter, chargeState: .notCharging, timeRemaining: nil,
                isLowPowerModeOn: next.isLowPowerModeOn)
            nextAdapter = PowerAdapter(watts: 70, name: "70W USB-C Power Adapter")
        }
        // Only publish real changes, so views and the menu bar icon don't redraw for nothing.
        if next != rawSnapshot {
            rawSnapshot = next
            willEstimate(next)
        }
        if nextAdapter != adapter { adapter = nextAdapter }
        reestimate()
    }

    /// Works the estimates out again for the latest reading, as after it, or when the history or the open apps
    /// changed. Takes well under a millisecond.
    func reestimate() {
        let nextEstimate = rawSnapshot.hasBattery ? estimator(rawSnapshot) : Estimate()
        var shown = rawSnapshot
        if let time = nextEstimate.time { shown.timeRemaining = time }
        if nextEstimate != estimate { estimate = nextEstimate }
        if shown != snapshot { snapshot = shown }
    }

    /// Reads the temperature, voltage and current: a handful of registry reads, done every few seconds while the panel's
    /// open, for its readings and to tell why charging is paused.
    func refreshReadings() {
        guard snapshot.hasBattery else { return }
        let next = readingsReader.read()
        if readings.map({ next.differsVisibly(from: $0) }) ?? true { readings = next }
    }

    /// Reads battery health in the background, unless a recent reading is at hand.
    func refreshHealthIfNeeded() {
        guard snapshot.hasBattery, !isReadingHealth else { return }
        if let healthReadAt, Date().timeIntervalSince(healthReadAt) < Self.healthMaxAge { return }
        isReadingHealth = true
        Task { [weak self] in
            let health = await BatteryHealthReader.read()
            guard let self else { return }
            isReadingHealth = false
            healthReadAt = Date()
            if health != self.health { self.health = health }
        }
    }

    #if DEBUG
        /// Shows a made-up state, for previews.
        func preview(
            _ snapshot: BatterySnapshot, health: BatteryHealth? = nil, readings: BatteryReadings? = nil, adapter: PowerAdapter? = nil
        ) {
            self.snapshot = snapshot
            rawSnapshot = snapshot
            estimate = estimator(snapshot)
            if let time = estimate.time { self.snapshot.timeRemaining = time }
            self.health = health
            self.readings = readings
            self.adapter = adapter
            healthReadAt = Date()
        }
    #endif
}
