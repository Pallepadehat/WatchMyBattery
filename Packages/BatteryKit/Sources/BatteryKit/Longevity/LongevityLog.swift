import Foundation

/// What the longevity pages stand on, beyond the vitals: the battery's capacity in milliamp-hours, its cells, and its
/// resistance, a day at a time, and every discharge, from unplugging to plugging in again.
///
/// Days are kept for good, like the health days, as a battery ages over years and a year of them is a few kilobytes.
/// Discharges are kept for ``dischargeRetention``.
public struct LongevityLog: Codable, Sendable, Equatable {
    /// One day of the battery's longevity figures.
    public struct Day: Codable, Sendable, Equatable, Identifiable {
        public let day: Date
        /// mAh, the last reading of the day (see ``BatteryPack``).
        public var designCapacity: Int?
        public var nominalCapacity: Int?
        public var fullChargeCapacity: Int?
        public var cellCount: Int?
        /// The gap between the highest and lowest cell, volts, from readings at rest: under load, the gap is wider for
        /// every battery, and says less.
        public var cellGap = ReadingStats()
        /// The pack's resistance, ohms, worked out from the readings (see ``ResistanceEstimate``).
        public var resistance = ReadingStats()
        /// The resistance the battery's controller works out, in its own units.
        public var gaugeResistance = ReadingStats()

        public init(day: Date) {
            self.day = day
        }

        public var id: Date { day }
    }

    /// The battery running the Mac, from being unplugged to being plugged in again.
    public struct Discharge: Codable, Sendable, Equatable, Identifiable {
        public let start: Date
        public let end: Date
        /// The level unplugged at, 0–100.
        public let from: Int
        /// The lowest it went.
        public let to: Int

        public init(start: Date, end: Date, from: Int, to: Int) {
            self.start = start
            self.end = end
            self.from = from
            self.to = to
        }

        public var id: Date { start }
        /// Percentage points used.
        public var depth: Int { max(from - to, 0) }
    }

    /// A discharge under way.
    struct OpenDischarge: Codable, Sendable, Equatable {
        let start: Date
        let from: Int
        var lowest: Int
        var lastSeen: Date
    }

    public private(set) var days: [Day] = []
    public private(set) var discharges: [Discharge] = []
    private(set) var open: OpenDischarge?
    /// The last reading, to pair with the next for the resistance. Not saved: a reading from before a restart is too
    /// old to pair anyway.
    private var lastSample: ResistanceEstimate.Sample?

    /// Two years of discharges: enough for any histogram, and a few hundred kilobytes at most.
    public static let dischargeRetention: TimeInterval = 2 * 365 * 24 * 3600
    /// Below this, unplugging and plugging back in isn't a discharge worth counting.
    static let minimumDepth = 1
    /// A level this far above the lowest, still on battery, means it charged unseen: macOS's level wobbles by a point.
    static let unseenChargeRise = 2
    /// A cell reading counts as at rest when less than this flows through the battery, in amps.
    public static let restingCurrent = 0.3

    public init(days: [Day] = [], discharges: [Discharge] = []) {
        self.days = days.sorted { $0.day < $1.day }
        self.discharges = discharges.sorted { $0.start < $1.start }
    }

    public var isEmpty: Bool { days.isEmpty && discharges.isEmpty }

    // MARK: - Recording

    /// Notes what the battery's controller says about its capacity and cells. `current` is what flows through the
    /// battery (amps, positive charging): a cell gap only counts at rest.
    public mutating func record(_ pack: BatteryPack, current: Double?, at date: Date = Date(), calendar: Calendar = .current) {
        update(calendar.startOfDay(for: date)) { day in
            if let value = pack.designCapacity { day.designCapacity = value }
            if let value = pack.nominalCapacity { day.nominalCapacity = value }
            if let value = pack.fullChargeCapacity { day.fullChargeCapacity = value }
            if !pack.cellVoltages.isEmpty { day.cellCount = pack.cellVoltages.count }
            if let gap = pack.cellGap, let current, abs(current) < Self.restingCurrent { day.cellGap.add(gap) }
            day.gaugeResistance.add(pack.gaugeResistance)
        }
    }

    /// Pairs a reading with the one before it for the battery's resistance.
    public mutating func record(_ sample: ResistanceEstimate.Sample, calendar: Calendar = .current) {
        defer { lastSample = sample }
        guard let lastSample, let resistance = ResistanceEstimate.between(lastSample, sample) else { return }
        update(calendar.startOfDay(for: sample.date)) { $0.resistance.add(resistance) }
    }

    /// Follows the level, to note each discharge: call it whenever the level or the power source changes.
    public mutating func track(level: Int, isPluggedIn: Bool, at date: Date = Date()) {
        if isPluggedIn {
            closeDischarge(at: date)
        } else if let current = open, level > current.lowest + Self.unseenChargeRise {
            // Higher than it went, on battery: it charged while nobody was watching (the app wasn't running).
            closeDischarge(at: current.lastSeen)
            open = OpenDischarge(start: date, from: level, lowest: level, lastSeen: date)
        } else if var current = open {
            current.lowest = min(current.lowest, level)
            current.lastSeen = date
            open = current
        } else {
            open = OpenDischarge(start: date, from: level, lowest: level, lastSeen: date)
        }
        trim(now: date)
    }

    /// Fills in the discharges from a level history, when there are none yet: so the histogram has something to show
    /// from the first day, rather than only from discharges after updating.
    public mutating func seedDischarges(from levels: [BatteryHistory.LevelPoint]) {
        guard discharges.isEmpty, open == nil else { return }
        discharges = Self.discharges(in: levels)
    }

    /// The discharges in a level history: each stretch on battery, from its first level to its lowest.
    public static func discharges(in levels: [BatteryHistory.LevelPoint]) -> [Discharge] {
        var log = LongevityLog()
        for point in levels.sorted(by: { $0.date < $1.date }) {
            log.track(level: point.percentage, isPluggedIn: point.isPluggedIn, at: point.date)
        }
        return log.discharges
    }

    public mutating func removeAll() {
        days = []
        discharges = []
        open = nil
        lastSample = nil
    }

    public func day(at day: Date) -> Day? { days.last { $0.day == day } }

    private mutating func closeDischarge(at date: Date) {
        guard let current = open else { return }
        open = nil
        let discharge = Discharge(start: current.start, end: date, from: current.from, to: current.lowest)
        guard discharge.depth >= Self.minimumDepth else { return }
        discharges.append(discharge)
    }

    private mutating func update(_ day: Date, _ change: (inout Day) -> Void) {
        if let index = days.lastIndex(where: { $0.day == day }) {
            change(&days[index])
        } else {
            var entry = Day(day: day)
            change(&entry)
            days.insert(entry, at: BatteryHistory.partitionIndex(in: days) { $0.day < day })
        }
    }

    private mutating func trim(now: Date) {
        let cutoff = now.addingTimeInterval(-Self.dischargeRetention)
        guard let first = discharges.first, first.end < cutoff else { return }
        discharges.removeAll { $0.end < cutoff }
    }

    /// The same log: the last reading, kept only to pair with the next, isn't part of it.
    public static func == (lhs: LongevityLog, rhs: LongevityLog) -> Bool {
        lhs.days == rhs.days && lhs.discharges == rhs.discharges && lhs.open == rhs.open
    }

    // MARK: - Saving

    private enum CodingKeys: String, CodingKey {
        case days, discharges, open
    }

    /// Reads a log saved with ``save(to:)``; an empty one when there's none, or it can't be read.
    public static func load(from url: URL) -> LongevityLog {
        guard let data = try? Data(contentsOf: url), let log = try? JSONDecoder().decode(LongevityLog.self, from: data) else {
            return LongevityLog()
        }
        return log
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
