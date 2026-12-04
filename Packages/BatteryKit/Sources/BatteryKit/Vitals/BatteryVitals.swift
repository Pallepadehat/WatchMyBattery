import Foundation

/// Which readings to look at.
public enum VitalsFilter: String, Sendable, CaseIterable, Identifiable {
    case all
    case onBattery
    case pluggedIn

    public var id: Self { self }
}

/// The battery's vital signs over time: its temperature, voltage, charging and discharging, what the Mac drew and the
/// charger gave, hour by hour, and its health (maximum capacity and charge cycles) day by day.
///
/// Readings come every few minutes, plugged in or not, and go into their hour's summary at once, so a year is 8,760
/// small rows whatever the reading rate. Hours are kept as long as the rest of the history; health days for good, as
/// the wear of a battery shows over years, and a year of them is a few kilobytes.
public struct BatteryVitals: Codable, Sendable, Equatable {
    /// One hour's readings, on battery and plugged in apart, so either can be looked at alone.
    public struct Hour: Codable, Sendable, Equatable, Identifiable {
        public let start: Date
        public var onBattery = VitalsStats()
        public var pluggedIn = VitalsStats()

        public init(start: Date) {
            self.start = start
        }

        public var id: Date { start }
        public var readings: Int { onBattery.readings + pluggedIn.readings }

        /// Every reading together.
        public var all: VitalsStats {
            var all = onBattery
            all.merge(pluggedIn)
            return all
        }

        public func stats(_ filter: VitalsFilter) -> VitalsStats {
            switch filter {
            case .all: all
            case .onBattery: onBattery
            case .pluggedIn: pluggedIn
            }
        }

        mutating func add(_ reading: VitalsReading) {
            if reading.isPluggedIn { pluggedIn.add(reading) } else { onBattery.add(reading) }
        }
    }

    /// The battery's health on one day.
    public struct HealthDay: Codable, Sendable, Equatable, Identifiable {
        public let day: Date
        /// 0–1, against when it was new.
        public var maximumCapacity: Double?
        public var cycleCount: Int?

        public init(day: Date, maximumCapacity: Double?, cycleCount: Int?) {
            self.day = day
            self.maximumCapacity = maximumCapacity
            self.cycleCount = cycleCount
        }

        public var id: Date { day }
    }

    public private(set) var hours: [Hour] = []
    public private(set) var health: [HealthDay] = []
    public var retention: TimeInterval

    public init(hours: [Hour] = [], health: [HealthDay] = [], retention: TimeInterval = UsageProfile.retention, now: Date = Date()) {
        self.hours = hours.sorted { $0.start < $1.start }
        self.health = health.sorted { $0.day < $1.day }
        self.retention = retention
        trim(now: now)
    }

    public var isEmpty: Bool { hours.isEmpty && health.isEmpty }

    // MARK: - Recording

    /// Adds a reading to its hour. Returns the hour's start, for the store to write that row.
    @discardableResult
    public mutating func record(_ reading: VitalsReading, at date: Date = Date(), calendar: Calendar = .current) -> Date {
        let start = calendar.dateInterval(of: .hour, for: date)?.start ?? date
        if let last = hours.indices.last, hours[last].start == start {
            hours[last].add(reading)
        } else if let index = hours.firstIndex(where: { $0.start == start }) {
            hours[index].add(reading)
        } else {
            var hour = Hour(start: start)
            hour.add(reading)
            let index = BatteryHistory.partitionIndex(in: hours) { $0.start < start }
            hours.insert(hour, at: index)
        }
        trim(now: date)
        return start
    }

    /// Notes the battery's health for the day. Returns the day when it changed something.
    @discardableResult
    public mutating func record(health reading: BatteryHealth, at date: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard reading.maximumCapacity != nil || reading.cycleCount != nil else { return nil }
        let day = calendar.startOfDay(for: date)
        let entry = HealthDay(day: day, maximumCapacity: reading.maximumCapacity, cycleCount: reading.cycleCount)
        if let index = health.firstIndex(where: { $0.day == day }) {
            guard health[index] != entry else { return nil }
            health[index] = entry
        } else {
            health.insert(entry, at: BatteryHistory.partitionIndex(in: health) { $0.day < day })
        }
        return day
    }

    /// The hour's summary, if there's one.
    public func hour(at start: Date) -> Hour? {
        let index = BatteryHistory.partitionIndex(in: hours) { $0.start < start }
        return index < hours.endIndex && hours[index].start == start ? hours[index] : nil
    }

    public func healthDay(at day: Date) -> HealthDay? { health.first { $0.day == day } }

    /// Lets go of hours older than ``retention``. Health days stay.
    public mutating func trim(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-retention)
        guard let first = hours.first, first.start < cutoff else { return }
        hours.removeFirst(BatteryHistory.partitionIndex(in: hours) { $0.start < cutoff })
    }

    public mutating func removeAll() {
        hours = []
        health = []
    }

    // MARK: - Reading

    /// The vitals from `start` to `end`, in hours, days or weeks, and by the hour of the day; only those on battery
    /// or plugged in, if `filter` says so.
    public func report(
        from start: Date, to end: Date, granularity: UsageReport.Granularity, filter: VitalsFilter = .all, calendar: Calendar = .current
    ) -> VitalsReport {
        let component: Calendar.Component =
            switch granularity {
            case .hour: .hour
            case .day: .day
            case .week: .weekOfYear
            }
        var periods: [VitalsReport.Period] = []
        var cursor = calendar.dateInterval(of: component, for: start)?.start ?? start
        while cursor < end {
            let next = calendar.date(byAdding: component, value: 1, to: cursor) ?? end
            periods.append(VitalsReport.Period(start: cursor, end: next))
            cursor = next
        }
        guard !periods.isEmpty else {
            return VitalsReport(granularity: granularity, filter: filter, periods: [], hoursOfDay: [], health: [], healthBefore: nil)
        }

        var whole = VitalsReport.Period(start: periods[0].start, end: end)
        var hoursOfDay = (0..<24).map { VitalsReport.HourOfDay(hour: $0) }
        var index = 0
        let first = BatteryHistory.partitionIndex(in: hours) { $0.start < periods[0].start }
        for hour in hours[first...] {
            guard hour.start < end else { break }
            while index < periods.count - 1, hour.start >= periods[index].end { index += 1 }
            periods[index].add(hour, filter: filter)
            whole.add(hour, filter: filter)
            hoursOfDay[calendar.component(.hour, from: hour.start) % 24].stats.merge(hour.stats(filter))
        }
        let rangeStart = calendar.startOfDay(for: periods[0].start)
        let inRange = health.filter { $0.day >= rangeStart && $0.day < end }
        let before = health.last { $0.day < rangeStart }
        var report = VitalsReport(
            granularity: granularity, filter: filter, periods: periods, hoursOfDay: hoursOfDay, health: inRange, healthBefore: before)
        report.whole = whole
        return report
    }
}
