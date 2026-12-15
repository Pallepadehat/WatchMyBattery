import Foundation

/// How hard the battery's days were on it: how long it sat full and how long it was warm, the two things that wear a
/// lithium-ion battery most, and how long the charge limit held it below full instead.
///
/// From the vitals' hours: each reading stands for the five minutes until the next (or its share of the hour, when
/// there were more), as in ``ChargeTime``.
public struct StressReport: Sendable, Equatable {
    public struct Period: Sendable, Equatable, Identifiable {
        public let start: Date
        public let end: Date
        /// Seconds plugged in and held full.
        public var full = 0.0
        /// Seconds at ``BatteryReadings/Warmth/warmFrom`` or warmer.
        public var warm = 0.0
        /// Seconds held at a charge limit (or by Optimized Battery Charging) below full: time it would otherwise have
        /// spent full.
        public var heldBelowFull = 0.0
        /// Seconds the readings cover.
        public var covered = 0.0

        public init(start: Date, end: Date) {
            self.start = start
            self.end = end
        }

        public var id: Date { start }
        public var isEmpty: Bool { covered <= 0 }
        /// Time full plus time warm: an hour both full and warm counts twice, as it's twice as hard on the battery.
        public var stress: Double { full + warm }

        mutating func add(_ hour: BatteryVitals.Hour) {
            guard hour.readings > 0 else { return }
            let each = min(ChargeTime.readingInterval, 3600 / Double(hour.readings))
            let all = hour.all
            covered += each * Double(hour.readings)
            warm += each * Double(all.warm)
            // Hours from before 0.5.1 didn't count holding; their zeros say nothing, so they add no time either way.
            guard hour.pluggedIn.tracksHolding else { return }
            full += each * Double(hour.pluggedIn.holdingFull)
            heldBelowFull += each * Double(hour.pluggedIn.holding - hour.pluggedIn.holdingFull)
        }

        mutating func merge(_ other: Period) {
            full += other.full
            warm += other.warm
            heldBelowFull += other.heldBelowFull
            covered += other.covered
        }
    }

    /// How hard on the battery, from the time full and warm in a typical day.
    public enum Level: Int, Sendable, Comparable {
        case low, moderate, high

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public let granularity: UsageReport.Granularity
    public let periods: [Period]
    public let whole: Period

    /// Stress hours a day up to which a day counts as easy on the battery, and from which it counts as hard.
    static let moderateFrom = 3.0 * 3600
    static let highFrom = 8.0 * 3600
    /// A day this stressed scores 100.
    static let fullScore = 16.0 * 3600

    public init(vitals: BatteryVitals, from start: Date, to end: Date, granularity: UsageReport.Granularity, calendar: Calendar = .current) {
        self.granularity = granularity
        let component = granularity.calendarComponent
        var periods: [Period] = []
        var cursor = calendar.dateInterval(of: component, for: start)?.start ?? start
        while cursor < end {
            let next = calendar.date(byAdding: component, value: 1, to: cursor) ?? end
            periods.append(Period(start: cursor, end: next))
            cursor = next
        }
        var whole = Period(start: periods.first?.start ?? start, end: end)
        var index = 0
        let first = BatteryHistory.partitionIndex(in: vitals.hours) { $0.start < (periods.first?.start ?? start) }
        for hour in vitals.hours[first...] {
            guard hour.start < end, !periods.isEmpty else { break }
            while index < periods.count - 1, hour.start >= periods[index].end { index += 1 }
            periods[index].add(hour)
            whole.add(hour)
        }
        self.periods = periods
        self.whole = whole
    }

    public var isEmpty: Bool { whole.isEmpty }

    /// Stress (time full plus time warm) in a typical day of the stretch, in seconds; `nil` without readings.
    public var stressPerDay: Double? {
        guard whole.covered > 0 else { return nil }
        return whole.stress / whole.covered * 24 * 3600
    }

    /// 0–100: none at all, to a day spent mostly full and warm.
    public var score: Int? {
        stressPerDay.map { Int((min($0 / Self.fullScore, 1) * 100).rounded()) }
    }

    public var level: Level? {
        guard let stressPerDay else { return nil }
        if stressPerDay >= Self.highFrom { return .high }
        if stressPerDay >= Self.moderateFrom { return .moderate }
        return .low
    }
}
