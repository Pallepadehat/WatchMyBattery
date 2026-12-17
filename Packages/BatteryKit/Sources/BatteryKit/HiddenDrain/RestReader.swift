import Foundation
import IOKit

/// The lid, and the battery's level finer than a percent: two registry reads, taken when something changes.
public enum RestReader {
    /// Whether the lid is closed; `false` on a Mac without one.
    public static func isLidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool ?? false
    }

    /// The battery's level, 0–100 with decimals, from the milliamp-hours its controller counts. A display off for ten
    /// minutes uses a fraction of a percent, which the whole percents macOS shows would miss. `nil` when the battery
    /// doesn't say.
    public static func level() -> Double? {
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(battery) }
        var properties: [String: Any] = [:]
        for key in ["AppleRawCurrentCapacity", "AppleRawMaxCapacity", "BatteryData"] {
            properties[key] = IORegistryEntryCreateCFProperty(battery, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        return level(fromRegistry: properties)
    }

    /// From the registry's properties: recent macOS versions keep them inside `BatteryData`. Separate so it can be tested.
    static func level(fromRegistry properties: [String: Any]) -> Double? {
        let data = properties["BatteryData"] as? [String: Any] ?? [:]
        func value(_ key: String) -> Int? { properties[key] as? Int ?? data[key] as? Int }
        guard let current = value("AppleRawCurrentCapacity"), let full = value("AppleRawMaxCapacity"), current >= 0, full > 0 else { return nil }
        // Intel Macs count in percent here, which is no finer, but just as right.
        return min(Double(current) / Double(full) * 100, 100)
    }
}
