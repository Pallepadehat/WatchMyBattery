import Foundation

/// Where the battery level is headed from now, on battery: a line to draw past "now" in the panel's chart, when it
/// should reach a low level and run out, and how long it should last, as a range when that's honest.
///
/// It starts at the pace the Mac is going now (macOS's own time left, which follows the current draw) and, over the
/// next hour or two, leans towards how fast the battery usually goes at each hour of the day, from the hourly history,
/// on weekdays or weekends as today is. So a forecast at 9:00 knows the afternoon is usually busier. With an app open
/// that the history knows makes the Mac work harder (or less hard), like Xcode, it also counts how fast the battery
/// usually goes while that app runs, rather than just the last few minutes. Without history, it's the current pace,
/// straight on.
///
/// The time left is worked out three ways: the likely one, and a faster and a slower one, from how much the current
/// pace, the last hour, the open app and the usual days disagree. When they agree, it's one figure; when they don't,
/// it's a range, like 4:10–5:20.
public struct BatteryForecast: Sendable, Equatable {
    /// What the forecast stands on.
    public enum Basis: Sendable, Equatable {
        /// The current pace only: there isn't enough history for this time of day yet.
        case currentPace
        /// The current pace, then how the battery usually goes at these hours.
        case usualDay
    }

    /// One step of the line, every ``step``.
    public struct Point: Sendable, Equatable, Identifiable {
        public let date: Date
        /// 0–100, not rounded: it's a line, not a reading.
        public let percentage: Double
        public var id: Date { date }

        public init(date: Date, percentage: Double) {
            self.date = date
            self.percentage = percentage
        }
    }

    /// How long the battery should last from now: the likely time, and the shortest and longest it could reasonably be.
    public struct TimeLeft: Sendable, Equatable {
        public let likely: TimeInterval
        public let shortest: TimeInterval
        public let longest: TimeInterval

        public init(likely: TimeInterval, shortest: TimeInterval, longest: TimeInterval) {
            self.likely = max(likely, 0)
            self.shortest = min(max(shortest, 0), self.likely)
            self.longest = max(longest, self.likely)
        }

        /// One figure says it: the range is within a quarter of an hour, or an eighth of the time, whichever is more.
        public var isSure: Bool {
            longest - shortest <= max(Self.sureWithin, likely * Self.sureShare)
        }

        /// The range to show, rounded to five minutes (ten from two hours up, where five would be false precision);
        /// `nil` when one figure says it, or the ends round to the same time.
        public var range: ClosedRange<TimeInterval>? {
            guard !isSure else { return nil }
            let step: TimeInterval = longest >= 2 * 3600 ? 10 * 60 : 5 * 60
            let low = max((shortest / step).rounded() * step, 5 * 60)
            let high = (longest / step).rounded() * step
            return high > low ? low...high : nil
        }

        public static let sureWithin: TimeInterval = 15 * 60
        public static let sureShare = 0.125
    }

    /// From now (the current level) to empty or the end of ``horizon``, whichever comes first.
    public let points: [Point]
    /// When it should reach ``lowLevel``, rounded down to five minutes; `nil` if it's already there, or not within the horizon.
    public let reachesLow: Date?
    /// When it should run out, rounded down to five minutes; `nil` if not within the horizon.
    public let runsOut: Date?
    /// The level ``reachesLow`` is for.
    public let lowLevel: Int
    public let basis: Basis
    /// How long it should last, past the horizon if need be.
    public let timeLeft: TimeLeft
    /// The open app the forecast counts on, "with Xcode open"; `nil` when none makes a difference the history knows of.
    public let session: AppSession?

    public init(
        points: [Point], reachesLow: Date?, runsOut: Date?, lowLevel: Int, basis: Basis, timeLeft: TimeLeft, session: AppSession? = nil
    ) {
        self.points = points
        self.reachesLow = reachesLow
        self.runsOut = runsOut
        self.lowLevel = lowLevel
        self.basis = basis
        self.timeLeft = timeLeft
        self.session = session
    }

    /// The line's resolution.
    public static let step: TimeInterval = 15 * 60
    /// How far ahead the line looks. Further than this, what you'll do with the Mac is anyone's guess.
    public static let horizon: TimeInterval = 12 * 3600
    /// How far the time left is worked out, step by step; past it, it carries on at the last pace.
    public static let timeLeftHorizon: TimeInterval = 48 * 3600
    /// How quickly the current pace gives way to the usual one: after this long, they count about the same.
    public static let paceHalfLife: TimeInterval = 50 * 60
    /// With an app open that sets the pace, it holds for longer: you're likely to keep working in it for a while.
    public static let sessionHalfLife: TimeInterval = 2 * 3600
    /// The faster and slower ends of the time left hold their pace this many times as long as the likely one.
    public static let extremeHold = 2.5
    /// An hour of the day needs this many earlier days with time on battery in it to say what's usual then.
    public static let daysNeeded = 3
    /// A day counts towards an hour once it had this much battery time in it.
    public static let minimumHourSeconds: TimeInterval = 15 * 60
    /// Slower than this (percentage points an hour) isn't going anywhere to forecast: a Mac idling at the login window, say.
    public static let slowestRate = 0.5
    /// Faster than this is a reading gone wrong, not a pace.
    public static let fastestRate = 60.0
}

/// Works out a ``BatteryForecast`` from the current pace and the hourly history.
public enum ForecastModel {
    /// The forecast from `snapshot` at `now`; `nil` unless the Mac is on battery and there's a pace to go on.
    ///
    /// - Parameters:
    ///   - snapshot: what macOS says, with its own time left: the current pace. Not one whose time left is already
    ///     this forecast's.
    ///   - profile: the hourly history, for how the battery usually goes at each hour of the day.
    ///   - history: the last day, for the current pace while macOS is still working out the time left, and the last
    ///     hour's.
    ///   - lowLevel: the level ``BatteryForecast/reachesLow`` is for.
    ///   - session: the open app that usually sets the pace, if any (see ``AppSession/choose(open:draws:apps:usualWatts:pointsPerJoule:)``).
    public static func forecast(
        snapshot: BatterySnapshot, profile: UsageProfile, history: BatteryHistory, now: Date = Date(), lowLevel: Int = 20,
        calendar: Calendar = .current, session: AppSession? = nil
    ) -> BatteryForecast? {
        guard snapshot.hasBattery, snapshot.chargeState == .discharging, snapshot.percentage > 0 else { return nil }
        let usual = usualRates(profile: profile, now: now, calendar: calendar)
        let sessionRate = session.map { clamp($0.pointsPerHour) }
        guard let instant = currentRate(snapshot: snapshot, history: history, now: now) ?? sessionRate ?? usual.overall?.mean else {
            return nil
        }
        let basis: BatteryForecast.Basis = usual.isEmpty ? .currentPace : .usualDay
        let recent = recentRate(snapshot: snapshot, history: history, now: now)

        // The likely pace for the next while: now, or halfway between now and how it usually goes with the open app.
        let likelyPace = sessionRate.map { (instant + $0) / 2 } ?? instant
        // The faster and slower ones: whatever the current pace, the last hour and the open app say, at the ends.
        let paces = [instant, recent, sessionRate].compactMap { $0 }
        let halfLife = session == nil ? BatteryForecast.paceHalfLife : BatteryForecast.sessionHalfLife
        let level = Double(snapshot.percentage)

        let likely = simulate(
            from: level, now: now, pace: likelyPace, halfLife: halfLife, lowLevel: lowLevel, recordsPoints: true, calendar: calendar
        ) { hour, weekend in usual.band(hour: hour, weekend: weekend)?.mean ?? usual.overall?.mean ?? likelyPace }
        // The ends hold their pace for longer: "if it keeps going like now" is what the range has to take in.
        let extremeHalfLife = halfLife * BatteryForecast.extremeHold
        let fast = simulate(
            from: level, now: now, pace: paces.max() ?? likelyPace, halfLife: extremeHalfLife, lowLevel: lowLevel, recordsPoints: false,
            calendar: calendar
        ) { hour, weekend in usual.band(hour: hour, weekend: weekend)?.high ?? usual.overall?.high ?? likelyPace }
        let slow = simulate(
            from: level, now: now, pace: paces.min() ?? likelyPace, halfLife: extremeHalfLife, lowLevel: lowLevel, recordsPoints: false,
            calendar: calendar
        ) { hour, weekend in usual.band(hour: hour, weekend: weekend)?.low ?? usual.overall?.low ?? likelyPace }

        let horizonEnd = now.addingTimeInterval(BatteryForecast.horizon)
        let within = { (date: Date?) in date.flatMap { $0 <= horizonEnd ? roundedDown($0) : nil } }
        return BatteryForecast(
            points: likely.points, reachesLow: within(likely.reachesLow), runsOut: within(likely.runsOut), lowLevel: lowLevel, basis: basis,
            timeLeft: .init(likely: likely.timeLeft(from: now), shortest: fast.timeLeft(from: now), longest: slow.timeLeft(from: now)),
            session: session)
    }

    /// To the five minutes before, so a time doesn't promise more than it knows.
    private static func roundedDown(_ date: Date, to step: TimeInterval = 5 * 60) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / step).rounded(.down) * step)
    }

    // MARK: - Running the level down

    /// One way the level could go, step by step.
    struct Run {
        var points: [BatteryForecast.Point] = []
        var reachesLow: Date?
        var runsOut: Date?
        /// Past ``BatteryForecast/timeLeftHorizon`` without running out: what was left then, and the pace.
        var leftOver: (date: Date, level: Double, rate: Double)?

        func timeLeft(from now: Date) -> TimeInterval {
            if let runsOut { return runsOut.timeIntervalSince(now) }
            guard let leftOver else { return 0 }
            return leftOver.date.timeIntervalSince(now) + leftOver.level / leftOver.rate * 3600
        }
    }

    /// Runs the level down from `level`, five minutes at a time: at `pace` now, fading (half as much after `halfLife`,
    /// and so on) into what `usual` gives for each hour of the day (on a weekend or not), until it runs out or
    /// ``BatteryForecast/timeLeftHorizon``. Points are kept for the line up to ``BatteryForecast/horizon``.
    static func simulate(
        from level: Double, now: Date, pace: Double, halfLife: TimeInterval, lowLevel: Int, recordsPoints: Bool, calendar: Calendar,
        usual: (_ hour: Int, _ weekend: Bool) -> Double
    ) -> Run {
        var run = Run()
        let fine: TimeInterval = 5 * 60
        var level = level
        var date = now
        if recordsPoints { run.points.append(.init(date: now, percentage: level)) }
        let end = now.addingTimeInterval(BatteryForecast.timeLeftHorizon)
        let pointsEnd = now.addingTimeInterval(BatteryForecast.horizon)
        var nextPoint = now.addingTimeInterval(BatteryForecast.step)
        // The usual rate only changes on the hour, so it's looked up once an hour rather than every step.
        var hourEnd = Date.distantPast
        var usualRate = pace
        var rate = pace
        while date < end {
            if date >= hourEnd {
                let interval = calendar.dateInterval(of: .hour, for: date)
                hourEnd = interval?.end ?? date.addingTimeInterval(3600)
                usualRate = usual(calendar.component(.hour, from: date), calendar.isDateInWeekend(date))
            }
            let weight = pow(0.5, date.timeIntervalSince(now) / halfLife)
            rate = clamp(weight * pace + (1 - weight) * usualRate)
            let before = level
            level -= rate * fine / 3600
            date = date.addingTimeInterval(fine)
            if run.reachesLow == nil, before > Double(lowLevel), level <= Double(lowLevel) {
                run.reachesLow = crossing(at: Double(lowLevel), from: before, to: level, ending: date, over: fine)
            }
            if level <= 0 {
                let out = crossing(at: 0, from: before, to: level, ending: date, over: fine)
                run.runsOut = out
                if recordsPoints, out <= pointsEnd { run.points.append(.init(date: out, percentage: 0)) }
                return run
            }
            if recordsPoints, date >= nextPoint, date <= pointsEnd {
                run.points.append(.init(date: date, percentage: level))
                nextPoint = nextPoint.addingTimeInterval(BatteryForecast.step)
            }
        }
        run.leftOver = (date, level, rate)
        return run
    }

    /// When, within the last step, the level passed `target`.
    private static func crossing(at target: Double, from before: Double, to after: Double, ending: Date, over duration: TimeInterval) -> Date {
        guard before > after else { return ending }
        let share = (before - target) / (before - after)
        return ending.addingTimeInterval(-duration * (1 - share))
    }

    static func clamp(_ rate: Double) -> Double {
        min(max(rate, BatteryForecast.slowestRate), BatteryForecast.fastestRate)
    }

    // MARK: - Paces

    /// Percentage points an hour at the pace the Mac is going now: from macOS's time left, or else from how the level
    /// fell over the last hour of the history. `nil` when neither says.
    static func currentRate(snapshot: BatterySnapshot, history: BatteryHistory, now: Date) -> Double? {
        if let remaining = snapshot.timeRemaining, remaining >= 60 {
            let rate = Double(snapshot.percentage) / (remaining / 3600)
            if rate.isFinite, rate > 0 { return clamp(rate) }
        }
        // macOS is still working it out (just unplugged, or just woken): the level's own fall over the last hour.
        return recentRate(snapshot: snapshot, history: history, now: now)
    }

    /// Percentage points an hour the level fell over the last hour on battery, since the last time it was plugged in;
    /// `nil` with too little of it to say (20 minutes and two points).
    static func recentRate(snapshot: BatterySnapshot, history: BatteryHistory, now: Date) -> Double? {
        let since = now.addingTimeInterval(-3600)
        let levels = history.levels(since: since)
        guard let lastPlugged = levels.lastIndex(where: \.isPluggedIn) ?? (levels.isEmpty ? nil : -1) else { return nil }
        let onBattery = levels[(lastPlugged + 1)...].filter { !$0.isPluggedIn }
        guard let first = onBattery.first else { return nil }
        let hours = now.timeIntervalSince(first.date) / 3600
        let fallen = first.percentage - snapshot.percentage
        guard hours >= 0.33, fallen >= 2 else { return nil }
        return clamp(Double(fallen) / hours)
    }

    /// How fast the battery usually goes, in percentage points an hour of battery time: the average, and the middle
    /// half of the days around it.
    struct Band: Sendable, Equatable {
        var mean: Double
        var low: Double
        var high: Double
    }

    /// How fast the battery usually goes at each hour of the day, on weekdays, weekends and all days together.
    struct UsualRates: Sendable, Equatable {
        var weekdays: [Int: Band] = [:]
        var weekends: [Int: Band] = [:]
        var allDays: [Int: Band] = [:]
        /// Over every hour together; `nil` with less than a few hours of it.
        var overall: Band?

        var isEmpty: Bool { allDays.isEmpty }

        /// For this hour on this kind of day when there's enough of those, or else on any day.
        func band(hour: Int, weekend: Bool) -> Band? {
            (weekend ? weekends : weekdays)[hour] ?? allDays[hour]
        }
    }

    /// The usual rates over the last two weeks before today. Hours without enough days of history are left out.
    static func usualRates(profile: UsageProfile, now: Date, calendar: Calendar) -> UsualRates {
        let today = calendar.startOfDay(for: now)
        let since = today.addingTimeInterval(-UsageProfile.retention)

        struct Pool {
            var drained = 0
            var seconds = 0.0
            /// One rate per day that had enough battery time in this hour.
            var dayRates: [Double] = []

            mutating func add(_ hour: UsageProfile.Hour, rate: Double?) {
                drained += hour.drained
                seconds += hour.batterySeconds
                // Hours are one a day for each hour of the day, so each one with enough in it is one more day.
                if let rate { dayRates.append(rate) }
            }
        }
        // Keyed by hour of the day, and 0 for weekdays, 1 for weekends, 2 for all days.
        var pools: [Int: Pool] = [:]
        var all = Pool()
        var day = DayCursor(calendar: calendar)
        var isWeekend = false
        for hour in profile.hours(since: since) where hour.start < today && hour.batterySeconds > 0 {
            let hourOfDay = calendar.component(.hour, from: hour.start)
            if day.move(to: hour.start) { isWeekend = calendar.isDateInWeekend(hour.start) }
            let rate = hour.batterySeconds >= BatteryForecast.minimumHourSeconds ? Double(hour.drained) / (hour.batterySeconds / 3600) : nil
            pools[hourOfDay * 3 + (isWeekend ? 1 : 0), default: Pool()].add(hour, rate: rate)
            pools[hourOfDay * 3 + 2, default: Pool()].add(hour, rate: rate)
            all.add(hour, rate: rate)
        }

        func band(_ pool: Pool, daysNeeded: Int) -> Band? {
            guard pool.dayRates.count >= daysNeeded, pool.seconds > 0 else { return nil }
            let mean = clamp(Double(pool.drained) / (pool.seconds / 3600))
            let sorted = pool.dayRates.sorted()
            let low = clamp(quantile(sorted, 0.25))
            let high = clamp(quantile(sorted, 0.75))
            return Band(mean: mean, low: min(low, mean), high: max(high, mean))
        }

        var rates = UsualRates()
        for (key, pool) in pools {
            guard let band = band(pool, daysNeeded: BatteryForecast.daysNeeded) else { continue }
            switch key % 3 {
            case 0: rates.weekdays[key / 3] = band
            case 1: rates.weekends[key / 3] = band
            default: rates.allDays[key / 3] = band
            }
        }
        // Overall needs a few hours' worth, or it's one afternoon speaking for every day.
        if all.seconds >= 4 * 3600 {
            let mean = clamp(Double(all.drained) / (all.seconds / 3600))
            rates.overall = band(all, daysNeeded: 6) ?? Band(mean: mean, low: mean, high: mean)
        }
        return rates
    }

    /// The value a share `q` (0–1) of the way through `sorted`, between neighbours.
    static func quantile(_ sorted: [Double], _ q: Double) -> Double {
        guard let first = sorted.first else { return 0 }
        guard sorted.count > 1 else { return first }
        let position = q * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(lower + 1, sorted.count - 1)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - Double(lower))
    }
}
