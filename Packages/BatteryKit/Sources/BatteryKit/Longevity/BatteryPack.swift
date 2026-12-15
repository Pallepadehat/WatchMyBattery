import Foundation
import IOKit

/// The battery as its own controller describes it: what it was made to hold, what it holds now, and each of its cells.
///
/// macOS rounds all of this into one "maximum capacity" percentage. The controller keeps the figures in milliamp-hours,
/// and a voltage for every cell (or group of cells wired side by side, a "bank"), which together say more about how a
/// battery is ageing than the percentage can.
public struct BatteryPack: Sendable, Equatable {
    /// What the battery was made to hold, mAh.
    public var designCapacity: Int?
    /// What it holds now, as the battery's controller works it out, mAh. macOS's maximum capacity is this against
    /// ``designCapacity``, rounded.
    public var nominalCapacity: Int?
    /// What it can give right now, at this temperature and age, mAh: a little below ``nominalCapacity``, and moving
    /// more from day to day.
    public var fullChargeCapacity: Int?
    /// Each cell's voltage, in volts, in the order the battery lists them.
    public var cellVoltages: [Double]
    /// The resistance the battery's controller has worked out for each cell, in its own units: only comparable with
    /// itself, over time.
    public var gaugeResistances: [Double]

    public init(
        designCapacity: Int? = nil, nominalCapacity: Int? = nil, fullChargeCapacity: Int? = nil, cellVoltages: [Double] = [],
        gaugeResistances: [Double] = []
    ) {
        self.designCapacity = designCapacity
        self.nominalCapacity = nominalCapacity
        self.fullChargeCapacity = fullChargeCapacity
        self.cellVoltages = cellVoltages
        self.gaugeResistances = gaugeResistances
    }

    public var isEmpty: Bool { designCapacity == nil && nominalCapacity == nil && cellVoltages.isEmpty }

    // MARK: - Capacity

    /// The volts a lithium-ion cell gives on average over a discharge, which turns milliamp-hours into watt-hours.
    /// Apple's own watt-hour figures work out to this, for the cells in its laptops.
    public static let nominalCellVoltage = 3.86

    /// The cells in series (how many ``cellVoltages`` there are), or three, as in every MacBook since 2016, when the
    /// battery doesn't say.
    public var cellsInSeries: Int { cellVoltages.isEmpty ? 3 : cellVoltages.count }

    /// Milliamp-hours as watt-hours, at the pack's nominal voltage.
    public func wattHours(_ milliampHours: Int) -> Double {
        Self.wattHours(milliampHours, cellsInSeries: cellsInSeries)
    }

    /// Milliamp-hours as watt-hours, for a pack of `cellsInSeries` cells.
    public static func wattHours(_ milliampHours: Int, cellsInSeries: Int) -> Double {
        Double(milliampHours) / 1000 * nominalCellVoltage * Double(cellsInSeries)
    }

    /// What it holds now against what it was made to hold, unrounded, 0–1: the battery's own figure behind macOS's
    /// percentage.
    public var capacityRatio: Double? {
        guard let designCapacity, let nominalCapacity, designCapacity > 0 else { return nil }
        return Double(nominalCapacity) / Double(designCapacity)
    }

    // MARK: - Cells

    /// The difference between the highest and lowest cell, in volts; `nil` with fewer than two cells.
    public var cellGap: Double? {
        guard cellVoltages.count >= 2, let low = cellVoltages.min(), let high = cellVoltages.max() else { return nil }
        return high - low
    }

    /// The gauge's resistances, averaged over the cells.
    public var gaugeResistance: Double? {
        let values = gaugeResistances.filter { $0 > 0 }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

/// Reads ``BatteryPack`` from the `AppleSmartBattery` IORegistry entry and the pack, bank and cell entries below it.
/// Read-only and needs no permission; a reading walks a dozen registry entries and takes well under a millisecond.
public enum BatteryPackReader {
    public static func read() -> BatteryPack? {
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(battery) }
        let top = properties(of: battery, keys: ["BatteryData", "DesignCapacity", "NominalChargeCapacity", "FullChargeCapacity", "AppleRawMaxCapacity"])
        var banks: [[String: Any]] = []
        var iterator = io_iterator_t()
        if IORegistryEntryCreateIterator(battery, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            while case let entry = IOIteratorNext(iterator), entry != IO_OBJECT_NULL {
                defer { IOObjectRelease(entry) }
                if IOObjectConformsTo(entry, "AppleSmartBatteryBank") != 0 { banks.append(properties(of: entry, keys: ["BatteryData"])) }
            }
        }
        let pack = pack(fromRegistry: top, banks: banks)
        return pack.isEmpty ? nil : pack
    }

    /// From the battery's registry properties, and each bank's. Separate so it can be tested with made-up ones.
    ///
    /// Recent macOS versions list each bank as an entry of its own, with its cell voltage and resistance in its
    /// `BatteryData`; earlier ones put an array of cell voltages in the battery's own `BatteryData`.
    public static func pack(fromRegistry top: [String: Any], banks: [[String: Any]] = []) -> BatteryPack {
        let data = top["BatteryData"] as? [String: Any] ?? [:]
        func int(_ key: String) -> Int? {
            let value = (top[key] as? Int) ?? (data[key] as? Int)
            return value.flatMap { $0 > 0 ? $0 : nil }
        }
        let bankData = banks.compactMap { $0["BatteryData"] as? [String: Any] }
        var voltages = bankData.compactMap { $0["CellVoltage"] as? Int }
        if voltages.isEmpty { voltages = data["CellVoltage"] as? [Int] ?? [] }
        let resistances = bankData.compactMap { ($0["WeightedRa"] as? Int).map(Double.init) }
        return BatteryPack(
            designCapacity: int("DesignCapacity"),
            nominalCapacity: int("NominalChargeCapacity"),
            fullChargeCapacity: int("FullChargeCapacity") ?? int("AppleRawMaxCapacity"),
            cellVoltages: voltages.filter { (2000...5000).contains($0) }.map { Double($0) / 1000 },
            gaugeResistances: resistances)
    }

    /// Only the keys asked for: the battery's entry also carries large blobs of telemetry nobody here needs.
    private static func properties(of entry: io_registry_entry_t, keys: [String]) -> [String: Any] {
        var properties: [String: Any] = [:]
        for key in keys {
            if let value = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() {
                properties[key] = value
            }
        }
        return properties
    }
}
