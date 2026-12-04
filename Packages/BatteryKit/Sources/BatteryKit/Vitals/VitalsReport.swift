import Foundation

/// How long the Mac spent on battery and on the charger, and what the battery did there, over some hours.
public struct ChargeTime: Sendable, Equatable {
    public var onBattery = 0.0
    public var charging = 0.0
    /// Plugged in and held below full: at a charge limit, or by Optimized Battery Charging.
    public var holding = 0.0
    /// Plugged in and held full.
    public var full = 0.0
    /// Times it reached its limit (or full) and started holding.
    public var limitReached = 0

    public init() {}

    public var pluggedIn: Double { charging + holding + full }
    public var total: Double { onBattery + pluggedIn }
    public var isEmpty: Bool { total <= 0 }

    /// About how long it stays on the charger once it's reached its limit (or full); `nil` before it has.
    public var heldPerArrival: Double? { limitReached > 0 ? (holding + full) / Double(limitReached) : nil }

    /// The time one reading stands for.
    public static let readingInterval: TimeInterval = 5 * 60

    mutating func add(_ hour: BatteryVitals.Hour) {
        guard hour.readings > 0, hour.pluggedIn.tracksHolding || hour.pluggedIn.readings == 0, hour.onBattery.tracksHolding || hour.onBattery.readings == 0
        else { return }
        let each = min(Self.readingInterval, 3600 / Double(hour.readings))
        let plugged = hour.pluggedIn
        onBattery += each * Double(hour.onBattery.readings)
        full += each * Double(plugged.holdingFull)
        holding += each * Double(plugged.holding - plugged.holdingFull)
        charging += each * Double(max(plugged.readings - plugged.holding, 0))
        limitReached += plugged.limitReached
    }

    mutating func merge(_ other: ChargeTime) {
        onBattery += other.onBattery
        charging += other.charging
        holding += other.holding
        full += other.full
        limitReached += other.limitReached
    }
}

/// ``BatteryVitals`` over a stretch of time, for charts: each hour, day or week, and the whole.
public struct VitalsReport: Sendable, Equatable {
    public struct Period: Sendable, Equatable, Identifiable {
        public let start: Date
        public let end: Date
        /// The readings the filter lets through.
        public var stats = VitalsStats()
        /// Every reading, and those plugged in, whatever the filter: for the share of time on the charger.
        public var allReadings = 0
        public var pluggedInReadings = 0
        /// Roughly how long it was warm, and how long the filtered readings cover: each reading stands for its share
        /// of its hour.
        public var warmSeconds = 0.0
        public var coveredSeconds = 0.0
        /// Where the time went, whatever the filter, from the hours that counted it (from 0.5.1): about how long the
        /// Mac was awake on battery, charging, holding below full, and holding full. Each reading stands for the five
        /// minutes until the next, or its share of the hour when there were more.
        public var charge = ChargeTime()

        public init(start: Date, end: Date) {
            self.start = start
            self.end = end
        }

        public var id: Date { start }
        public var interval: DateInterval { DateInterval(start: start, end: max(start, end)) }
        public var isEmpty: Bool { stats.isEmpty }

        mutating func add(_ hour: BatteryVitals.Hour, filter: VitalsFilter) {
            let shown = hour.stats(filter)
            stats.merge(shown)
            allReadings += hour.readings
            pluggedInReadings += hour.pluggedIn.readings
            charge.add(hour)
            guard hour.readings > 0 else { return }
            coveredSeconds += 3600 * Double(shown.readings) / Double(hour.readings)
            warmSeconds += 3600 * Double(shown.warm) / Double(hour.readings)
        }
    }

    /// One hour of the day (0–23) over the whole stretch: when in the day it runs warm, or draws the most.
    public struct HourOfDay: Sendable, Equatable, Identifiable {
        public let hour: Int
        public var stats = VitalsStats()

        public var id: Int { hour }
    }

    public let granularity: UsageReport.Granularity
    public let filter: VitalsFilter
    public let periods: [Period]
    public let hoursOfDay: [HourOfDay]
    /// Health days in the stretch, oldest first.
    public let health: [BatteryVitals.HealthDay]
    /// The last health reading from before it, to say how much changed.
    public let healthBefore: BatteryVitals.HealthDay?
    /// Everything in the stretch together.
    public internal(set) var whole: Period

    init(
        granularity: UsageReport.Granularity, filter: VitalsFilter, periods: [Period], hoursOfDay: [HourOfDay], health: [BatteryVitals.HealthDay],
        healthBefore: BatteryVitals.HealthDay?
    ) {
        self.granularity = granularity
        self.filter = filter
        self.periods = periods
        self.hoursOfDay = hoursOfDay
        self.health = health
        self.healthBefore = healthBefore
        whole = Period(start: periods.first?.start ?? .distantPast, end: periods.last?.end ?? .distantPast)
    }

    public var isEmpty: Bool { whole.isEmpty }

    /// The share of the time on the charger, 0–1, whatever the filter.
    public var pluggedInShare: Double? { whole.allReadings > 0 ? Double(whole.pluggedInReadings) / Double(whole.allReadings) : nil }

    /// The hour of the day the Mac draws the most on average, when one stands out: a fifth or more above the others.
    public var busiestHour: Int? {
        let means = hoursOfDay.compactMap { hour in hour.stats.system.mean.map { (hour.hour, $0) } }
        guard means.count >= 6, let top = means.max(by: { $0.1 < $1.1 }) else { return nil }
        let others = means.filter { $0.0 != top.0 }.map(\.1)
        let average = others.reduce(0, +) / Double(others.count)
        return average > 0 && top.1 >= average * 1.2 ? top.0 : nil
    }

    /// The hottest hour of the day on average, when one stands out: a degree or more above the day's average.
    public var warmestHour: Int? {
        let means = hoursOfDay.compactMap { hour in hour.stats.temperature.mean.map { (hour.hour, $0) } }
        guard means.count >= 6, let top = means.max(by: { $0.1 < $1.1 }) else { return nil }
        let average = means.map(\.1).reduce(0, +) / Double(means.count)
        return top.1 - average >= 1 ? top.0 : nil
    }

    /// How the maximum capacity moved over the stretch, in points of capacity (0–1): negative is wear.
    public var capacityChange: Double? {
        guard let (first, last) = ends(\.maximumCapacity) else { return nil }
        return last - first
    }

    /// Charge cycles added over the stretch.
    public var cyclesAdded: Int? {
        guard let (first, last) = ends(\.cycleCount) else { return nil }
        return max(last - first, 0)
    }

    /// The first and last readings of something, from the last day before the stretch (or its first) to its last:
    /// `nil` unless they're two different days, as one reading has nothing to compare with.
    private func ends<Value>(_ value: KeyPath<BatteryVitals.HealthDay, Value?>) -> (Value, Value)? {
        let days = ([healthBefore].compactMap { $0 } + health).filter { $0[keyPath: value] != nil }
        guard let first = days.first, let last = days.last, first.day != last.day,
            let from = first[keyPath: value], let to = last[keyPath: value]
        else { return nil }
        return (from, to)
    }
}
