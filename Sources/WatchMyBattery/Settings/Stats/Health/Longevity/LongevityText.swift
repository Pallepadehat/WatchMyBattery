import BatteryKit
import Foundation

/// How the longevity pages' figures read.
enum LongevityText {
    /// "6,249 mAh".
    static func milliampHours(_ value: Int) -> String {
        Measurement(value: Double(value), unit: UnitElectricCharge.milliampereHours)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// "72.4 Wh".
    static func wattHours(_ value: Double) -> String {
        VitalsText.number(value, digits: 1) + " Wh"
    }

    /// "12 mV", from volts.
    static func millivolts(_ volts: Double) -> String {
        Measurement(value: volts * 1000, unit: UnitElectricPotentialDifference.millivolts)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// "118 mΩ", from ohms.
    static func milliohms(_ ohms: Double) -> String {
        Measurement(value: ohms * 1000, unit: UnitElectricResistance.milliohms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// "March 2028".
    static func month(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).year())
    }

    /// "+12%" or "−3%", for a change as a share of where it started.
    static func change(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always()))
    }

    /// Points of capacity (0–1) as "1.2 points".
    static func points(_ fraction: Double) -> String {
        String(localized: "\(VitalsText.number(fraction * 100, digits: 1)) points")
    }
}

/// The longevity rows' lines and sparklines in Stats › Health's list.
enum LongevitySummary {
    static func line(_ page: VitalsPage, in reports: LongevityReports) -> String? {
        switch page {
        case .capacity: capacity(reports)
        case .cells: cells(reports)
        case .resistance: resistance(reports)
        case .stress: stress(reports.stress)
        case .depth: depth(reports.depth)
        default: nil
        }
    }

    static func sparkline(_ page: VitalsPage, in reports: LongevityReports) -> [Double] {
        switch page {
        case .capacity: reports.nominalCapacities
        case .cells: reports.cellGap.points.map(\.mean)
        case .resistance: reports.resistance.points.map(\.mean)
        case .stress: reports.stress.periods.filter { !$0.isEmpty }.map(\.stress)
        case .depth: reports.depth.buckets.map { Double($0.count) }
        default: []
        }
    }

    private static func capacity(_ reports: LongevityReports) -> String? {
        guard let nominal = reports.nominalCapacity, let design = reports.designCapacity else { return nil }
        let holds = String(localized: "Holds \(LongevityText.milliampHours(nominal)) of \(LongevityText.milliampHours(design))")
        guard case .reaches(let date) = reports.capacityTrend.outlook else { return holds }
        return String(localized: "\(holds), \(VitalsText.percent(CapacityTrend.threshold)) around \(LongevityText.month(date))")
    }

    private static func cells(_ reports: LongevityReports) -> String? {
        switch reports.cellBalance {
        case .uneven(let gap): return String(localized: "\(LongevityText.millivolts(gap)) apart at rest, more than they should be")
        case .balanced:
            guard let gap = reports.cellGap.recent else { return String(localized: "Level with each other at rest") }
            return String(localized: "Within \(LongevityText.millivolts(gap)) of each other at rest")
        case nil:
            guard let pack = reports.pack, let gap = pack.cellGap else { return nil }
            return String(localized: "\(pack.cellVoltages.count) cells, \(LongevityText.millivolts(gap)) apart right now")
        }
    }

    private static func resistance(_ reports: LongevityReports) -> String? {
        guard let recent = reports.resistance.recent else { return nil }
        let about = String(localized: "About \(LongevityText.milliohms(recent))")
        guard let change = reports.resistance.change, let since = reports.resistance.firstDay, abs(change) >= 0.02 else { return about }
        return String(localized: "\(about), \(LongevityText.change(change)) since \(LongevityText.month(since))")
    }

    private static func stress(_ report: StressReport) -> String? {
        guard let perDay = report.stressPerDay, let level = report.level else { return nil }
        return String(localized: "\(level.title): \(HistoryText.duration(perDay)) a day full or warm")
    }

    private static func depth(_ depth: DischargeDepth) -> String? {
        guard let average = depth.averageDepth else { return nil }
        return String(localized: "\(depth.discharges) discharges, \(VitalsText.percent(average / 100)) on average")
    }
}

extension StressReport.Level {
    var title: String {
        switch self {
        case .low: String(localized: "Low")
        case .moderate: String(localized: "Moderate")
        case .high: String(localized: "High")
        }
    }
}
