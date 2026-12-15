import Foundation

/// A run of readings in brief: how many, their total, the lowest and the highest. Enough for an average and a range,
/// and two of them merge into one, so hours add up to days and days to weeks.
public struct ReadingStats: Codable, Sendable, Equatable {
    public private(set) var count = 0
    public private(set) var sum = 0.0
    public private(set) var low: Double?
    public private(set) var high: Double?

    public init() {}

    public init(_ values: [Double]) {
        for value in values { add(value) }
    }

    public var isEmpty: Bool { count == 0 }
    public var mean: Double? { count > 0 ? sum / Double(count) : nil }

    public mutating func add(_ value: Double?) {
        guard let value, value.isFinite else { return }
        count += 1
        sum += value
        low = min(low ?? value, value)
        high = max(high ?? value, value)
    }

    public mutating func merge(_ other: ReadingStats) {
        guard other.count > 0, let otherLow = other.low, let otherHigh = other.high else { return }
        count += other.count
        sum += other.sum
        low = min(low ?? otherLow, otherLow)
        high = max(high ?? otherHigh, otherHigh)
    }
}

/// A set of readings in brief: the range and average of each vital sign.
public struct VitalsStats: Codable, Sendable, Equatable {
    public private(set) var readings = 0
    public private(set) var temperature = ReadingStats()
    public private(set) var voltage = ReadingStats()
    /// Watts into the battery, while it charged.
    public private(set) var charging = ReadingStats()
    /// Watts out of it, as positive numbers, while it ran the Mac.
    public private(set) var discharging = ReadingStats()
    /// The whole Mac's draw.
    public private(set) var system = ReadingStats()
    /// What came from the charger, while plugged in.
    public private(set) var charger = ReadingStats()
    public private(set) var level = ReadingStats()
    /// Readings with the battery at ``BatteryReadings/Warmth/warmFrom`` or above.
    public private(set) var warm = 0
    /// Readings plugged in but not charging: held at a limit, or full.
    public private(set) var holding = 0
    /// Of those, the ones held at full (``fullFrom`` or more), where a battery wears fastest.
    public private(set) var holdingFull = 0
    /// How many times it reached its limit (or full) and started holding.
    public private(set) var limitReached = 0
    /// Whether ``holding`` and ``limitReached`` were counted: hours from before 0.5.1 didn't, so their zeros say
    /// nothing.
    public private(set) var tracksHolding = false

    /// Holding at this level or above counts as sitting full.
    public static let fullFrom = 99
    /// A battery moving less than this is resting: neither charging nor running the Mac.
    static let idleWatts = 0.1

    public init() {}

    public var isEmpty: Bool { readings == 0 }

    public mutating func add(_ reading: VitalsReading) {
        readings += 1
        temperature.add(reading.temperature)
        voltage.add(reading.voltage)
        if let watts = reading.batteryWatts {
            if watts > Self.idleWatts { charging.add(watts) } else if watts < -Self.idleWatts { discharging.add(-watts) }
        }
        system.add(reading.systemWatts)
        charger.add(reading.chargerWatts)
        level.add(reading.percentage.map(Double.init))
        if let celsius = reading.temperature, celsius >= BatteryReadings.Warmth.warmFrom { warm += 1 }
        tracksHolding = true
        if reading.isHolding {
            holding += 1
            if (reading.percentage ?? 0) >= Self.fullFrom { holdingFull += 1 }
        }
        if reading.reachedLimit { limitReached += 1 }
    }

    public mutating func merge(_ other: VitalsStats) {
        readings += other.readings
        temperature.merge(other.temperature)
        voltage.merge(other.voltage)
        charging.merge(other.charging)
        discharging.merge(other.discharging)
        system.merge(other.system)
        charger.merge(other.charger)
        level.merge(other.level)
        warm += other.warm
        if other.tracksHolding { tracksHolding = true }
        holding += other.holding
        holdingFull += other.holdingFull
        limitReached += other.limitReached
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case readings, temperature, voltage, charging, discharging, system, charger, level, warm
        case holding, holdingFull, limitReached, tracksHolding
    }

    /// Hours saved before 0.5.1 have no holding counts, and say so with ``tracksHolding``.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        readings = try container.decode(Int.self, forKey: .readings)
        temperature = try container.decode(ReadingStats.self, forKey: .temperature)
        voltage = try container.decode(ReadingStats.self, forKey: .voltage)
        charging = try container.decode(ReadingStats.self, forKey: .charging)
        discharging = try container.decode(ReadingStats.self, forKey: .discharging)
        system = try container.decode(ReadingStats.self, forKey: .system)
        charger = try container.decode(ReadingStats.self, forKey: .charger)
        level = try container.decode(ReadingStats.self, forKey: .level)
        warm = try container.decode(Int.self, forKey: .warm)
        holding = try container.decodeIfPresent(Int.self, forKey: .holding) ?? 0
        holdingFull = try container.decodeIfPresent(Int.self, forKey: .holdingFull) ?? 0
        limitReached = try container.decodeIfPresent(Int.self, forKey: .limitReached) ?? 0
        tracksHolding = try container.decodeIfPresent(Bool.self, forKey: .tracksHolding) ?? false
    }
}
