import BatteryKit
import Foundation

/// What Stats › Health's longevity pages show for a period, worked out together, once, whenever the log, the vitals or
/// the period change: never while drawing.
struct LongevityReports {
    /// The pack as it is now, read as the reports are made.
    let pack: BatteryPack?
    /// The newest day the log has the capacities for, when the pack can't be read now.
    let latestDay: LongevityLog.Day?
    /// Where the maximum capacity is headed (from the health days, whatever the period: it needs months).
    let capacityTrend: CapacityTrend
    let cellGap: LongevityTrend
    let cellBalance: CellBalance?
    let resistance: LongevityTrend
    let gaugeResistance: LongevityTrend
    let stress: StressReport
    let depth: DischargeDepth
    /// The capacity the log has for each day of the period, mAh, for the sparkline.
    let nominalCapacities: [Double]

    init(log: LongevityLog, vitals: BatteryVitals, pack: BatteryPack?, from start: Date, to end: Date, granularity: UsageReport.Granularity) {
        self.pack = pack
        latestDay = log.days.last { $0.nominalCapacity != nil }
        capacityTrend = CapacityTrend(health: vitals.health, now: end)
        cellGap = LongevityTrend(days: log.days, value: \.cellGap, from: start, to: end)
        cellBalance = CellBalance(days: log.days)
        resistance = LongevityTrend(days: log.days, value: \.resistance, from: start, to: end)
        gaugeResistance = LongevityTrend(days: log.days, value: \.gaugeResistance, from: start, to: end)
        // By the day at the shortest: an hour of stress says nothing.
        stress = StressReport(vitals: vitals, from: start, to: end, granularity: granularity == .hour ? .day : granularity)
        depth = DischargeDepth(discharges: log.discharges, from: start, to: end)
        nominalCapacities = log.days.filter { $0.day >= start && $0.day < end }.compactMap { $0.nominalCapacity.map(Double.init) }
    }

    /// What it was made to hold, and what it holds now, mAh: from the pack now, or the log's latest day.
    var designCapacity: Int? { pack?.designCapacity ?? latestDay?.designCapacity }
    var nominalCapacity: Int? { pack?.nominalCapacity ?? latestDay?.nominalCapacity }

    /// Watt-hours for milliamp-hours, at the pack's nominal voltage.
    func wattHours(_ milliampHours: Int) -> Double {
        BatteryPack.wattHours(milliampHours, cellsInSeries: pack?.cellsInSeries ?? latestDay?.cellCount ?? 3)
    }
}
