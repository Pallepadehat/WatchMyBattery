import Foundation
import Testing

@testable import BatteryKit

private let day: TimeInterval = 24 * 3600
private let start = Date(timeIntervalSince1970: 1_780_000_000)

@Suite struct BatteryPackTests {
    /// The shape macOS 26 and later uses: the capacities in the battery's `BatteryData`, a cell voltage in each bank's.
    @Test func readsCapacitiesAndBanks() {
        let top: [String: Any] = [
            "BatteryData": ["DesignCapacity": 6249, "NominalChargeCapacity": 5068, "FullChargeCapacity": 4916] as [String: Any]
        ]
        let banks: [[String: Any]] = [3770, 3785, 3782].map { ["BatteryData": ["CellVoltage": $0, "WeightedRa": 94] as [String: Any]] }
        let pack = BatteryPackReader.pack(fromRegistry: top, banks: banks)
        #expect(pack.designCapacity == 6249)
        #expect(pack.nominalCapacity == 5068)
        #expect(pack.fullChargeCapacity == 4916)
        #expect(pack.cellVoltages == [3.770, 3.785, 3.782])
        #expect(abs((pack.cellGap ?? 0) - 0.015) < 1e-9)
        #expect(pack.gaugeResistance == 94)
    }

    /// Earlier macOS versions: an array of cell voltages in the battery's own `BatteryData`.
    @Test func readsTheOlderCellArray() {
        let top: [String: Any] = ["DesignCapacity": 5103, "BatteryData": ["CellVoltage": [4101, 4099, 0]] as [String: Any]]
        let pack = BatteryPackReader.pack(fromRegistry: top)
        #expect(pack.designCapacity == 5103)
        #expect(pack.cellVoltages == [4.101, 4.099])
    }

    @Test func turnsMilliampHoursIntoWattHours() {
        // Apple's 14-inch MacBook Pro: 6,249 mAh, 72.4 Wh.
        let pack = BatteryPack(designCapacity: 6249, cellVoltages: [3.8, 3.8, 3.8])
        #expect(abs(pack.wattHours(6249) - 72.4) < 0.1)
        #expect(BatteryPack(designCapacity: 6249).cellsInSeries == 3)
    }

    @Test func givesTheUnroundedCapacity() {
        let pack = BatteryPack(designCapacity: 6249, nominalCapacity: 5068)
        #expect(abs((pack.capacityRatio ?? 0) - 0.811) < 0.001)
        #expect(BatteryPack(designCapacity: 0, nominalCapacity: 5068).capacityRatio == nil)
    }
}

@Suite struct ResistanceEstimateTests {
    private func sample(_ seconds: TimeInterval, volts: Double, amps: Double, level: Int = 60, temperature: Double? = 30) -> ResistanceEstimate.Sample {
        ResistanceEstimate.Sample(date: start.addingTimeInterval(seconds), voltage: volts, current: amps, level: level, temperature: temperature)
    }

    @Test func worksOutResistanceFromAJump() {
        // 1 A more out of the battery, and the voltage sags by 0.12 V: 0.12 Ω.
        let resistance = ResistanceEstimate.between(sample(0, volts: 11.40, amps: -0.5), sample(300, volts: 11.28, amps: -1.5))
        #expect(abs((resistance ?? 0) - 0.12) < 1e-9)
    }

    @Test func ignoresSmallJumpsLongGapsAndMovedLevels() {
        #expect(ResistanceEstimate.between(sample(0, volts: 11.4, amps: -1), sample(300, volts: 11.39, amps: -1.2)) == nil)
        #expect(ResistanceEstimate.between(sample(0, volts: 11.4, amps: -0.5), sample(900, volts: 11.28, amps: -1.5)) == nil)
        #expect(ResistanceEstimate.between(sample(0, volts: 11.4, amps: -0.5), sample(300, volts: 11.28, amps: -1.5, level: 57)) == nil)
        #expect(ResistanceEstimate.between(sample(0, volts: 11.4, amps: -0.5, temperature: 30), sample(300, volts: 11.28, amps: -1.5, temperature: 36)) == nil)
    }

    @Test func ignoresImplausibleResults() {
        // The voltage rose as more was drawn: something else moved.
        #expect(ResistanceEstimate.between(sample(0, volts: 11.2, amps: -0.5), sample(300, volts: 11.4, amps: -1.5)) == nil)
    }
}

@Suite struct LongevityLogTests {
    @Test func notesDischargesFromUnpluggingToPluggingIn() {
        var log = LongevityLog()
        log.track(level: 100, isPluggedIn: true, at: start)
        log.track(level: 100, isPluggedIn: false, at: start.addingTimeInterval(60))
        log.track(level: 70, isPluggedIn: false, at: start.addingTimeInterval(3600))
        log.track(level: 42, isPluggedIn: false, at: start.addingTimeInterval(7200))
        log.track(level: 42, isPluggedIn: true, at: start.addingTimeInterval(7300))
        #expect(log.discharges.count == 1)
        #expect(log.discharges.first?.from == 100)
        #expect(log.discharges.first?.depth == 58)
    }

    @Test func splitsAChargeItDidNotSee() {
        var log = LongevityLog()
        log.track(level: 80, isPluggedIn: false, at: start)
        log.track(level: 50, isPluggedIn: false, at: start.addingTimeInterval(3600))
        // The app wasn't running while it charged; the next level it sees, on battery, is higher.
        log.track(level: 90, isPluggedIn: false, at: start.addingTimeInterval(day))
        log.track(level: 75, isPluggedIn: false, at: start.addingTimeInterval(day + 3600))
        log.track(level: 75, isPluggedIn: true, at: start.addingTimeInterval(day + 3700))
        #expect(log.discharges.map(\.depth) == [30, 15])
    }

    @Test func skipsUnplugsThatUsedNothing() {
        var log = LongevityLog()
        log.track(level: 80, isPluggedIn: false, at: start)
        log.track(level: 80, isPluggedIn: true, at: start.addingTimeInterval(60))
        #expect(log.discharges.isEmpty)
    }

    @Test func seedsFromAHistoryOnlyOnce() {
        let levels = [
            BatteryHistory.LevelPoint(date: start, percentage: 90, isPluggedIn: false),
            BatteryHistory.LevelPoint(date: start.addingTimeInterval(3600), percentage: 60, isPluggedIn: false),
            BatteryHistory.LevelPoint(date: start.addingTimeInterval(3700), percentage: 60, isPluggedIn: true),
        ]
        var log = LongevityLog()
        log.seedDischarges(from: levels)
        #expect(log.discharges.map(\.depth) == [30])
        log.seedDischarges(from: levels + levels)
        #expect(log.discharges.count == 1)
    }

    @Test func countsCellGapsOnlyAtRest() {
        var log = LongevityLog()
        let pack = BatteryPack(designCapacity: 6249, nominalCapacity: 5068, cellVoltages: [3.70, 3.76, 3.72])
        log.record(pack, current: -2.5, at: start)
        #expect(log.days.first?.cellGap.isEmpty == true)
        log.record(pack, current: -0.1, at: start.addingTimeInterval(300))
        #expect(log.days.count == 1)
        #expect(abs((log.days.first?.cellGap.mean ?? 0) - 0.06) < 1e-9)
        #expect(log.days.first?.nominalCapacity == 5068)
    }

    @Test func pairsReadingsForResistance() {
        var log = LongevityLog()
        log.record(ResistanceEstimate.Sample(date: start, voltage: 11.40, current: -0.5, level: 60, temperature: 30))
        log.record(ResistanceEstimate.Sample(date: start.addingTimeInterval(300), voltage: 11.28, current: -1.5, level: 60, temperature: 30))
        #expect(log.days.first?.resistance.count == 1)
    }

    @Test func survivesSavingAndLoading() throws {
        var log = LongevityLog()
        log.record(BatteryPack(designCapacity: 6249, nominalCapacity: 5068, cellVoltages: [3.7, 3.71]), current: 0, at: start)
        log.track(level: 90, isPluggedIn: false, at: start)
        log.track(level: 60, isPluggedIn: true, at: start.addingTimeInterval(3600))
        let url = FileManager.default.temporaryDirectory.appending(path: "Longevity-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try log.save(to: url)
        #expect(LongevityLog.load(from: url) == log)
    }
}

@Suite struct CapacityTrendTests {
    /// A capacity falling a point a month from 90%, with 30 cycles a month.
    private func health(days count: Int, from capacity: Double = 0.9, perMonth: Double = 0.01) -> [BatteryVitals.HealthDay] {
        (0..<count).map { index in
            let months = Double(index) / 30.4375
            return BatteryVitals.HealthDay(
                day: start.addingTimeInterval(Double(index) * day), maximumCapacity: capacity - months * perMonth, cycleCount: 300 + Int(months * 30))
        }
    }

    @Test func forecastsWhenItReaches80Percent() throws {
        let days = health(days: 120)
        let now = try #require(days.last?.day)
        let trend = CapacityTrend(health: days, now: now)
        guard case .reaches(let date) = trend.outlook else {
            Issue.record("Expected a date, got \(trend.outlook)")
            return
        }
        // Four months in, it's at about 86%: six more points, at a point a month.
        let months = date.timeIntervalSince(now) / CapacityTrend.month
        #expect(abs(months - 6) < 0.3)
        #expect(abs((trend.wearPerMonth ?? 0) - 0.01) < 0.001)
        #expect(abs((trend.cyclesPerMonth ?? 0) - 30) < 1)
        // A point a month over 30 cycles a month: 3.3 points every hundred cycles.
        #expect(abs((trend.wearPer100Cycles ?? 0) - 0.0333) < 0.003)
    }

    @Test func saysNothingWithoutAMonthOfHistory() throws {
        let days = health(days: 20)
        let trend = CapacityTrend(health: days, now: try #require(days.last?.day))
        #expect(trend.outlook == .unknown)
        #expect(trend.wearPerMonth == nil)
    }

    @Test func knowsWhenItsAlreadyThere() throws {
        let days = health(days: 60, from: 0.81)
        #expect(CapacityTrend(health: days, now: try #require(days.last?.day)).outlook == .reached)
    }

    @Test func isSteadyWhenItIsNotFalling() throws {
        let days = health(days: 90, perMonth: 0)
        #expect(CapacityTrend(health: days, now: try #require(days.last?.day)).outlook == .steady)
    }
}

@Suite struct StressReportTests {
    /// A day of readings: plugged in and full for `fullHours`, held at a limit for `limitHours`, warm for `warmHours`.
    private func vitals(fullHours: Int, limitHours: Int, warmHours: Int) -> BatteryVitals {
        var vitals = BatteryVitals(retention: 400 * day, now: start)
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: start)
        for hour in 0..<24 {
            for minute in stride(from: 0, to: 60, by: 5) {
                let date = midnight.addingTimeInterval(Double(hour * 3600 + minute * 60))
                let full = hour < fullHours
                let limit = !full && hour < fullHours + limitHours
                let reading = VitalsReading(
                    temperature: hour < warmHours ? 39 : 30, percentage: full ? 100 : limit ? 80 : 60, isPluggedIn: full || limit, isHolding: full || limit)
                vitals.record(reading, at: date, calendar: calendar)
            }
        }
        return vitals
    }

    @Test func addsUpTimeFullWarmAndHeldByTheLimit() {
        let midnight = Calendar.current.startOfDay(for: start)
        let report = StressReport(
            vitals: vitals(fullHours: 6, limitHours: 4, warmHours: 2), from: midnight, to: midnight.addingTimeInterval(day), granularity: .day)
        #expect(report.periods.count == 1)
        #expect(abs(report.whole.full - 6 * 3600) < 1)
        #expect(abs(report.whole.heldBelowFull - 4 * 3600) < 1)
        #expect(abs(report.whole.warm - 2 * 3600) < 1)
        #expect(abs((report.stressPerDay ?? 0) - 8 * 3600) < 1)
        #expect(report.level == .high)
        #expect(report.score == 50)
    }

    @Test func callsAnEasyDayLow() {
        let midnight = Calendar.current.startOfDay(for: start)
        let report = StressReport(
            vitals: vitals(fullHours: 1, limitHours: 10, warmHours: 0), from: midnight, to: midnight.addingTimeInterval(day), granularity: .day)
        #expect(report.level == .low)
    }

    @Test func isEmptyWithoutReadings() {
        let report = StressReport(vitals: BatteryVitals(), from: start, to: start.addingTimeInterval(day), granularity: .day)
        #expect(report.isEmpty)
        #expect(report.score == nil)
    }
}

@Suite struct DischargeDepthTests {
    private func discharge(_ index: Int, from: Int, to: Int) -> LongevityLog.Discharge {
        LongevityLog.Discharge(
            start: start.addingTimeInterval(Double(index) * day), end: start.addingTimeInterval(Double(index) * day + 3600), from: from, to: to)
    }

    @Test func sortsDischargesByDepth() {
        let depth = DischargeDepth(discharges: [discharge(0, from: 100, to: 95), discharge(1, from: 90, to: 40), discharge(2, from: 100, to: 0)])
        #expect(depth.discharges == 3)
        #expect(depth.buckets.first { $0.from == 0 }?.count == 1)
        #expect(depth.buckets.first { $0.from == 50 }?.count == 1)
        // A whole battery goes in the last bucket.
        #expect(depth.buckets.first { $0.from == 90 }?.count == 1)
        #expect(abs((depth.averageDepth ?? 0) - 155.0 / 3) < 1e-9)
        #expect(abs((depth.deepShare ?? 0) - 1.0 / 3) < 1e-9)
    }

    @Test func poursDischargesIntoCycles() {
        // 40 + 60 is a cycle; 70 is the next one's first 70 points, then 30 of 50 completes it, and 20 starts another.
        let all = [discharge(0, from: 90, to: 50), discharge(1, from: 80, to: 20), discharge(2, from: 100, to: 30), discharge(3, from: 90, to: 40)]
        let cycles = DischargeDepth(discharges: all).cycles
        #expect(cycles.map(\.parts) == [[20], [70, 30], [40, 60]])
        #expect(cycles.first?.isComplete == false)
        #expect(cycles.last?.isComplete == true)
    }

    @Test func onlyCountsTheStretchAskedFor() {
        let all = [discharge(0, from: 90, to: 50), discharge(10, from: 80, to: 20)]
        let depth = DischargeDepth(discharges: all, from: start.addingTimeInterval(5 * day))
        #expect(depth.discharges == 1)
    }
}

@Suite struct LongevityTrendTests {
    private func days(_ gaps: [Double]) -> [LongevityLog.Day] {
        gaps.enumerated().map { index, gap in
            var entry = LongevityLog.Day(day: start.addingTimeInterval(Double(index) * day))
            entry.cellGap.add(gap)
            entry.resistance.add(0.1 + Double(index) * 0.001)
            return entry
        }
    }

    @Test func comparesTheLastWeekWithTheFirst() {
        let trend = LongevityTrend(days: days(Array(repeating: 0.01, count: 30)), value: \.resistance)
        // From about 0.103 Ω in the first week to about 0.126 Ω in the last.
        #expect(trend.points.count == 30)
        #expect(abs((trend.change ?? 0) - (0.126 / 0.103 - 1)) < 0.01)
    }

    @Test func waitsForTwoSeparateWeeks() {
        #expect(LongevityTrend(days: days(Array(repeating: 0.01, count: 10)), value: \.resistance).change == nil)
    }

    @Test func flagsCellsDriftingApart() {
        #expect(CellBalance(days: days([0.01, 0.01, 0.012])) == .balanced)
        guard case .uneven(let gap) = CellBalance(days: days([0.01, 0.06, 0.07, 0.08])) else {
            Issue.record("Expected the cells to read as uneven")
            return
        }
        #expect(abs(gap - 0.07) < 1e-9)
        #expect(CellBalance(days: []) == nil)
    }
}
