import Foundation

/// The battery's internal resistance, worked out from how its voltage moves when the current through it jumps.
///
/// A battery behaves like a steady voltage behind a small resistance: `V = V₀ + I·R`, with the current positive while
/// charging. Between two readings close together, at the same charge level and temperature, `V₀` hasn't moved, so the
/// change in voltage over the change in current is the resistance. One pair is noisy (the voltage takes a while to
/// settle after a jump); the median of many, a day at a time, is a fair figure, and it rises as a battery wears.
public enum ResistanceEstimate {
    /// One reading of the battery.
    public struct Sample: Sendable, Equatable {
        public var date: Date
        /// Volts.
        public var voltage: Double
        /// Amps, positive into the battery.
        public var current: Double
        /// 0–100.
        public var level: Int
        /// °C.
        public var temperature: Double?

        public init(date: Date, voltage: Double, current: Double, level: Int, temperature: Double?) {
            self.date = date
            self.voltage = voltage
            self.current = current
            self.level = level
            self.temperature = temperature
        }
    }

    /// Readings further apart than this have drifted too far to compare: the vitals are read every five minutes.
    static let maximumGap: TimeInterval = 6 * 60
    /// The current has to move at least this much, or the voltage change is mostly noise.
    static let minimumJump = 0.5
    /// Resistance changes with temperature, so the two readings have to be close.
    static let maximumTemperatureChange = 3.0
    /// What a laptop battery pack can plausibly read, in ohms; outside this, the pair caught something else moving.
    static let plausible = 0.01...1.0

    /// The pack's resistance in ohms, from two readings; `nil` unless they're close enough to compare.
    public static func between(_ first: Sample, _ second: Sample) -> Double? {
        let elapsed = second.date.timeIntervalSince(first.date)
        guard elapsed > 0, elapsed <= maximumGap, abs(second.level - first.level) <= 1 else { return nil }
        let jump = second.current - first.current
        guard abs(jump) >= minimumJump else { return nil }
        if let a = first.temperature, let b = second.temperature, abs(a - b) > maximumTemperatureChange { return nil }
        let resistance = (second.voltage - first.voltage) / jump
        return plausible.contains(resistance) ? resistance : nil
    }
}
