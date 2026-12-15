import Foundation
import IOKit

/// The battery's electrical state right now: what the battery controller measures.
public struct BatteryReadings: Sendable, Equatable {
    /// Degrees Celsius.
    public var temperature: Double?
    /// Volts.
    public var voltage: Double?
    /// Amps: positive flowing into the battery (charging), negative out of it.
    public var current: Double?

    public init(temperature: Double? = nil, voltage: Double? = nil, current: Double? = nil) {
        self.temperature = temperature
        self.voltage = voltage
        self.current = current
    }

    public var isEmpty: Bool { temperature == nil && voltage == nil && current == nil }

    /// Watts in (positive) or out (negative) of the battery itself, not the whole Mac: on the adapter, the Mac runs
    /// from the adapter and this is only what the battery takes.
    public var batteryWatts: Double? {
        guard let voltage, let current else { return nil }
        return voltage * current
    }

    /// How warm the battery is, as a lithium-ion cell sees it.
    public var warmth: Warmth? {
        guard let temperature else { return nil }
        if temperature >= Warmth.hotFrom { return .hot }
        if temperature >= Warmth.warmFrom { return .warm }
        return .normal
    }

    public enum Warmth: Sendable, Equatable {
        case normal
        /// Charging slows down around here, and time spent this warm wears a battery faster.
        case warm
        /// macOS will hold back charging.
        case hot

        /// A battery being charged sits around 35 °C as a matter of course, so warm starts a little above that.
        public static let warmFrom = 38.0
        public static let hotFrom = 40.0
    }

    /// Changed enough to be worth redrawing: a tenth of a degree, a hundredth of a volt or amp is noise.
    public func differsVisibly(from other: BatteryReadings) -> Bool {
        func moved(_ a: Double?, _ b: Double?, by step: Double) -> Bool {
            switch (a, b) {
            case (nil, nil): false
            case (let a?, let b?): abs(a - b) >= step
            default: true
            }
        }
        return moved(temperature, other.temperature, by: 0.5) || moved(voltage, other.voltage, by: 0.02)
            || moved(current, other.current, by: 0.05)
    }
}

/// Reads ``BatteryReadings`` from the battery controller (the `AppleSmartBattery` IORegistry entry), and the
/// temperature from the System Management Controller when the registry no longer has it (it moved there in
/// recent macOS versions). Both are read-only and need no permission; a reading takes a fraction of a millisecond.
public final class BatteryReadingsReader: @unchecked Sendable {
    private let service: io_service_t
    private let smc = SMCReader()

    public init() {
        service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    }

    deinit {
        if service != IO_OBJECT_NULL { IOObjectRelease(service) }
    }

    public func read() -> BatteryReadings {
        guard service != IO_OBJECT_NULL else { return BatteryReadings() }
        var properties: [String: Any] = [:]
        for key in Self.registryKeys {
            if let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() {
                properties[key] = value
            }
        }
        var readings = Self.readings(fromRegistry: properties)
        if readings.temperature == nil {
            readings.temperature = Self.temperature(fromSMC: Self.smcTemperatureKeys.compactMap { smc.readFloat($0) })
        }
        return readings
    }

    static let registryKeys = ["Voltage", "InstantAmperage", "Amperage", "Temperature", "VirtualTemperature"]
    /// The battery's temperature sensors.
    static let smcTemperatureKeys = ["TB0T", "TB1T", "TB2T"]

    /// From the registry's properties. Separate so it can be tested with made-up ones.
    public static func readings(fromRegistry properties: [String: Any]) -> BatteryReadings {
        let millivolts = properties["Voltage"] as? Int
        let milliamps = (properties["InstantAmperage"] ?? properties["Amperage"]) as? Int
        // Hundredths of a degree Celsius, where it's still there.
        let centidegrees = (properties["Temperature"] ?? properties["VirtualTemperature"]) as? Int
        return BatteryReadings(
            temperature: centidegrees.flatMap { $0 > 0 ? Double($0) / 100 : nil }.flatMap(plausibleTemperature),
            voltage: millivolts.flatMap { $0 > 0 ? Double($0) / 1000 : nil },
            current: milliamps.map { Double($0) / 1000 }
        )
    }

    /// The average of the sensors that read something sensible.
    public static func temperature(fromSMC values: [Double]) -> Double? {
        let sensible = values.compactMap(plausibleTemperature)
        guard !sensible.isEmpty else { return nil }
        return sensible.reduce(0, +) / Double(sensible.count)
    }

    private static func plausibleTemperature(_ celsius: Double) -> Double? {
        (-20...90).contains(celsius) ? celsius : nil
    }
}
