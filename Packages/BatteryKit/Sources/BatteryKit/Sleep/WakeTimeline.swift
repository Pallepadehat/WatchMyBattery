import Foundation

/// What woke a sleeping Mac, as far as macOS says.
public enum WakeReason: String, Codable, Sendable, CaseIterable {
    /// The Wi‑Fi chip: a push notification, or something on the network asking for the Mac.
    case network
    /// A Bluetooth device.
    case bluetooth
    /// A timer macOS set: Power Nap, backups, mail and other upkeep.
    case scheduled
    /// The charger was connected or disconnected.
    case charger
    /// The lid was opened.
    case lid
    /// The keyboard, the trackpad or the power button.
    case person
    case other

    /// From a line in macOS's power log: "DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake(0x70070000) wifibt
    /// SMC.OutboxNotEmpty bluetooth-pcie/". Before the slash is the hardware that raised its hand, after it the kind of
    /// wake. What a person did comes first: a Bluetooth keyboard wakes the Mac through Bluetooth, but someone typed.
    public init(logMessage message: String) {
        let cause = (message.range(of: "due to ").map { message[$0.upperBound...] } ?? Substring(message)).lowercased()
        let words = Set(cause.split { $0 == " " || $0 == "/" }.map(String.init))
        func mentions(_ needles: String...) -> Bool { needles.contains { cause.contains($0) } }

        if words.contains("lid") || mentions("ec.lidopen") {
            self = .lid
        } else if mentions("hid activity", "useractivity", "pwrbtn", "powerbutton", "multi-touch") {
            self = .person
        } else if mentions("usb-c_plug", "acattach", "acdetach") {
            self = .charger
        } else if mentions("bluetooth") {
            self = .bluetooth
        } else if mentions("wifi", "wlan", "arpt", "network") {
            self = .network
        } else if words.contains("rtc") || mentions("maintenance", "sleepservice", "alarm") {
            self = .scheduled
        } else {
            self = .other
        }
    }
}

/// A line of macOS's power log: the Mac waking or going back to sleep.
public struct PowerLogEvent: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Awake with the screen dark, for upkeep or the network.
        case darkWake
        case fullWake
        /// A dark wake someone turned into a real one.
        case darkToFull
        case sleep
    }

    public var date: Date
    public var kind: Kind
    public var reason: WakeReason
    /// Charge level, 0–100.
    public var level: Int?
    public var isPluggedIn: Bool

    public init(date: Date, kind: Kind, reason: WakeReason, level: Int?, isPluggedIn: Bool) {
        self.date = date
        self.kind = kind
        self.reason = reason
        self.level = level
        self.isPluggedIn = isPluggedIn
    }
}

/// What woke the Mac during one sleep.
///
/// A Mac asleep wakes itself often, for a few seconds at a time: hundreds of times a night isn't unusual. So wakes for
/// the same reason close together are kept as one ``Run``, which is also how people would tell it: "the network, 40
/// times between two and three".
public struct WakeTimeline: Codable, Sendable, Equatable {
    public struct Run: Codable, Sendable, Equatable, Identifiable {
        public var reason: WakeReason
        public var start: Date
        public var end: Date
        public var count: Int
        /// Seconds awake, all of them together.
        public var awake: TimeInterval
        /// Percentage points the battery went down from each of these wakes until the next one. macOS logs whole
        /// percents, so one wake's says little, and a run's or a night's says more.
        public var used: Int

        public init(reason: WakeReason, start: Date, end: Date, count: Int, awake: TimeInterval, used: Int) {
            self.reason = reason
            self.start = start
            self.end = end
            self.count = count
            self.awake = awake
            self.used = used
        }

        public var id: String { "\(start.timeIntervalSinceReferenceDate)-\(reason.rawValue)" }
    }

    /// In the order they began.
    public var runs: [Run]
    /// What ended the sleep, which isn't one of the ``runs``.
    public var endedBy: WakeReason?

    /// Wakes for the same reason this close together are one run.
    static let closeTogether: TimeInterval = 15 * 60
    /// A sleep keeps at most this many runs; past it, wakes further apart are put together too.
    static let maximumRuns = 40

    public init(runs: [Run] = [], endedBy: WakeReason? = nil) {
        self.runs = runs
        self.endedBy = endedBy
    }

    public var count: Int { runs.reduce(0) { $0 + $1.count } }
    public var awake: TimeInterval { runs.reduce(0) { $0 + $1.awake } }

    /// The wakes between going to sleep and waking, from the power log. `endLevel` is the level once awake.
    public init(events: [PowerLogEvent], from start: Date, to end: Date, endLevel: Int) {
        struct Wake {
            var date: Date
            var reason: WakeReason
            var isFull: Bool
            var level: Int?
            var isPluggedIn: Bool
            var awake: TimeInterval?
        }
        var wakes: [Wake] = []
        // The log and the notifications don't keep quite the same time: the last wake may be noted just after it.
        let window = start...end.addingTimeInterval(5)
        for event in events.sorted(by: { $0.date < $1.date }) where window.contains(event.date) {
            switch event.kind {
            case .darkWake, .fullWake:
                wakes.append(
                    Wake(
                        date: event.date, reason: event.reason, isFull: event.kind == .fullWake, level: event.level, isPluggedIn: event.isPluggedIn))
            case .darkToFull:
                if let last = wakes.indices.last, wakes[last].awake == nil {
                    wakes[last].isFull = true
                    // "Notification" says less than the charger that set it off.
                    if event.reason != .other { wakes[last].reason = event.reason }
                } else {
                    wakes.append(Wake(date: event.date, reason: event.reason, isFull: true, level: event.level, isPluggedIn: event.isPluggedIn))
                }
            case .sleep:
                if let last = wakes.indices.last, wakes[last].awake == nil {
                    wakes[last].awake = max(event.date.timeIntervalSince(wakes[last].date), 0)
                }
            }
        }

        var found: [Run] = []
        var ending: WakeReason?
        for (index, wake) in wakes.enumerated() {
            if index == wakes.count - 1, wake.isFull, wake.awake == nil {
                ending = wake.reason
                break
            }
            let next = index + 1 < wakes.count ? wakes[index + 1] : nil
            var used = 0
            // On the adapter at either end, the level says nothing about what it used.
            if !wake.isPluggedIn, next?.isPluggedIn != true, let level = wake.level {
                used = max(level - (next.map { $0.level ?? level } ?? endLevel), 0)
            }
            let awake = wake.awake ?? max(end.timeIntervalSince(wake.date), 0)
            found.append(Run(reason: wake.reason, start: wake.date, end: wake.date.addingTimeInterval(awake), count: 1, awake: awake, used: used))
        }
        self.init(runs: Self.gathered(found), endedBy: ending)
    }

    /// Puts wakes for the same reason close together into one run, reaching further until few enough are left.
    private static func gathered(_ wakes: [Run]) -> [Run] {
        var reach = closeTogether
        while true {
            var runs: [Run] = []
            var latest: [WakeReason: Int] = [:]
            for wake in wakes {
                if let index = latest[wake.reason], wake.start.timeIntervalSince(runs[index].end) <= reach {
                    runs[index].end = max(runs[index].end, wake.end)
                    runs[index].count += wake.count
                    runs[index].awake += wake.awake
                    runs[index].used += wake.used
                } else {
                    latest[wake.reason] = runs.count
                    runs.append(wake)
                }
            }
            if runs.count <= maximumRuns { return runs }
            reach *= 2
        }
    }

    /// One figure per reason over several sleeps, the most wakes first.
    public static func totals(of timelines: [WakeTimeline]) -> [Total] {
        var totals: [WakeReason: Total] = [:]
        for run in timelines.flatMap(\.runs) {
            var total = totals[run.reason] ?? Total(reason: run.reason)
            total.count += run.count
            total.awake += run.awake
            total.used += run.used
            totals[run.reason] = total
        }
        return totals.values.sorted { ($1.count, $1.awake, $0.reason.rawValue) < ($0.count, $0.awake, $1.reason.rawValue) }
    }

    public struct Total: Sendable, Equatable, Identifiable {
        public var reason: WakeReason
        public var count = 0
        public var awake: TimeInterval = 0
        public var used = 0

        public init(reason: WakeReason, count: Int = 0, awake: TimeInterval = 0, used: Int = 0) {
            self.reason = reason
            self.count = count
            self.awake = awake
            self.used = used
        }

        public var id: WakeReason { reason }
    }
}
