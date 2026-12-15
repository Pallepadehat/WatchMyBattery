import Foundation

/// What the battery and the Mac were doing at one moment: one reading for ``BatteryVitals``.
public struct VitalsReading: Sendable, Equatable {
    /// °C.
    public var temperature: Double?
    /// Volts.
    public var voltage: Double?
    /// Watts into the battery (positive, charging) or out of it (negative).
    public var batteryWatts: Double?
    /// What the whole Mac draws.
    public var systemWatts: Double?
    /// What comes in from the charger; `nil` on battery.
    public var chargerWatts: Double?
    /// The charge level, 0–100.
    public var percentage: Int?
    public var isPluggedIn: Bool
    /// Plugged in but not charging: held at a charge limit, by Optimized Battery Charging, or full.
    public var isHolding: Bool
    /// It started holding since the reading before: it just reached its limit (or full).
    public var reachedLimit: Bool

    public init(
        temperature: Double? = nil, voltage: Double? = nil, batteryWatts: Double? = nil, systemWatts: Double? = nil, chargerWatts: Double? = nil,
        percentage: Int? = nil, isPluggedIn: Bool = false, isHolding: Bool = false, reachedLimit: Bool = false
    ) {
        self.temperature = temperature
        self.voltage = voltage
        self.batteryWatts = batteryWatts
        self.systemWatts = systemWatts
        self.chargerWatts = chargerWatts
        self.percentage = percentage
        self.isPluggedIn = isPluggedIn
        self.isHolding = isPluggedIn && isHolding
        self.reachedLimit = isPluggedIn && isHolding && reachedLimit
    }

    /// From what the battery controller reads.
    public init(
        readings: BatteryReadings, flow: PowerFlow?, percentage: Int?, isPluggedIn: Bool, isHolding: Bool = false, reachedLimit: Bool = false
    ) {
        self.init(
            temperature: readings.temperature, voltage: readings.voltage, batteryWatts: readings.batteryWatts, systemWatts: flow?.systemWatts,
            chargerWatts: isPluggedIn ? flow?.chargerWatts : nil, percentage: percentage, isPluggedIn: isPluggedIn, isHolding: isHolding,
            reachedLimit: reachedLimit)
    }
}
