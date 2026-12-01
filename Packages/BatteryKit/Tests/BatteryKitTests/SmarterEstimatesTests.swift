import Foundation
import Testing

@testable import BatteryKit

// 0.6.0: time left as a range, time to full that knows charging slows down, estimates that know which apps are
// open, each app's draw while running, and how much of the Mac's draw the apps account for.

private let copenhagen: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Copenhagen")!
    calendar.firstWeekday = 2
    return calendar
}()

/// Midnight on Monday 2 November 2026, in Copenhagen.
private let monday = copenhagen.date(from: DateComponents(year: 2026, month: 11, day: 2))!
private func at(day: Int, hour: Double) -> Date { monday.addingTimeInterval(Double(day) * 24 * 3600 + hour * 3600) }

private let xcode = BatteryHistory.AppIdentity(name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode")
private let safari = BatteryHistory.AppIdentity(name: "Safari", bundleIdentifier: "com.apple.Safari")
private let knownApps = [xcode.key: xcode, safari.key: safari]

/// An hour on battery from `hour`, using `drained` points, with the apps sampled over all of it and the Mac at `watts`.
private func useHour(_ profile: inout UsageProfile, day: Int, hour: Double, drained: Int, joules: [String: Double] = [:], watts: Double = 10) {
    let start = at(day: day, hour: hour)
    profile.record(level: .init(date: start, percentage: 80, isPluggedIn: false))
    profile.record(level: .init(date: start.addingTimeInterval(3599), percentage: 80 - drained, isPluggedIn: false))
    profile.record(level: .init(date: start.addingTimeInterval(3600), percentage: 80 - drained, isPluggedIn: true))
    for step in 1...12 {
        profile.record(
            BatteryHistory.EnergySample(
                date: start.addingTimeInterval(Double(step) * 300), seconds: 300, joules: joules.mapValues { $0 / 12 }, systemWatts: watts),
            apps: knownApps)
    }
}

private func emptyProfile(now: Date) -> UsageProfile {
    UsageProfile(hours: [], apps: [:], lastLevel: nil, now: now, retention: 365 * 24 * 3600)
}

private func onBattery(_ percentage: Int, minutesLeft: Double?) -> BatterySnapshot {
    BatterySnapshot(percentage: percentage, powerSource: .battery, chargeState: .discharging, timeRemaining: minutesLeft.map { $0 * 60 })
}

private func charging(_ percentage: Int, minutesLeft: Double? = nil, target: Int = 100) -> BatterySnapshot {
    BatterySnapshot(
        percentage: percentage, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: minutesLeft.map { $0 * 60 }, chargeTarget: target,
        targetReason: target < 100 ? .chargeLimit : nil)
}

// MARK: - Time left as a range

struct TimeLeftRangeTests {
    @Test func withoutHistoryItsOneFigure() throws {
        let now = at(day: 10, hour: 9)
        let forecast = try #require(
            ForecastModel.forecast(
                snapshot: onBattery(50, minutesLeft: 300), profile: emptyProfile(now: now), history: BatteryHistory(), now: now, calendar: copenhagen))
        // Nothing to disagree with macOS: its own five hours, as one figure.
        #expect(abs(forecast.timeLeft.likely - 5 * 3600) <= 5 * 60)
        #expect(forecast.timeLeft.isSure)
        #expect(forecast.timeLeft.range == nil)
    }

    @Test func daysThatVaryGiveARange() throws {
        let now = at(day: 10, hour: 9)
        var profile = emptyProfile(now: now)
        // Some days the late morning is light, some days heavy.
        for day in 3..<10 {
            for hour in 9..<15 { useHour(&profile, day: day, hour: Double(hour), drained: day.isMultiple(of: 2) ? 6 : 22) }
        }
        let forecast = try #require(
            ForecastModel.forecast(snapshot: onBattery(80, minutesLeft: 6 * 60), profile: profile, history: BatteryHistory(), now: now, calendar: copenhagen)
        )
        let time = forecast.timeLeft
        #expect(!time.isSure)
        #expect(time.shortest < time.likely)
        #expect(time.likely < time.longest)
        let range = try #require(time.range)
        #expect(range.lowerBound < range.upperBound)
    }

    @Test func weekendsAreLookedUpOnTheirOwn() throws {
        // Two weeks: weekdays busy, weekends light, every hour from 8 to 20.
        let saturday = at(day: 12, hour: 10)
        var profile = emptyProfile(now: saturday)
        for day in -2..<12 {
            let weekend = copenhagen.isDateInWeekend(at(day: day, hour: 12))
            for hour in 8..<20 { useHour(&profile, day: day, hour: Double(hour), drained: weekend ? 4 : 20) }
        }
        let snapshot = onBattery(90, minutesLeft: 9 * 60)  // 10 points an hour right now
        let onSaturday = try #require(
            ForecastModel.forecast(snapshot: snapshot, profile: profile, history: BatteryHistory(), now: saturday, calendar: copenhagen))
        let onMonday = try #require(
            ForecastModel.forecast(snapshot: snapshot, profile: profile, history: BatteryHistory(), now: at(day: 14, hour: 10), calendar: copenhagen))
        // A light weekend lasts longer than a busy weekday from the same start.
        #expect(onSaturday.timeLeft.likely > onMonday.timeLeft.likely + 2 * 3600)
    }

    @Test func aBusyLastHourWidensIt() throws {
        let now = at(day: 10, hour: 9)
        var history = BatteryHistory()
        history.record(charging(80), at: now.addingTimeInterval(-70 * 60))
        history.record(onBattery(80, minutesLeft: nil), at: now.addingTimeInterval(-60 * 60))
        history.record(onBattery(60, minutesLeft: nil), at: now.addingTimeInterval(-1 * 60))
        // macOS says 60% lasts 12 hours (5 an hour), but the last hour went at 20.
        let forecast = try #require(
            ForecastModel.forecast(
                snapshot: onBattery(60, minutesLeft: 12 * 60), profile: emptyProfile(now: now), history: history, now: now, calendar: copenhagen))
        #expect(abs(forecast.timeLeft.likely - 12 * 3600) <= 10 * 60)
        // If it keeps going like the last hour for a while, before settling back, it's hours less.
        #expect(forecast.timeLeft.shortest < forecast.timeLeft.likely - 2 * 3600)
        #expect(forecast.timeLeft.shortest > 3 * 3600)
        #expect(forecast.timeLeft.range != nil)
    }

    @Test func carriesOnPastTheLine() throws {
        let now = at(day: 10, hour: 9)
        // 100% with 40 hours left: the line stops at twelve, the time left doesn't.
        let forecast = try #require(
            ForecastModel.forecast(
                snapshot: onBattery(100, minutesLeft: 40 * 60), profile: emptyProfile(now: now), history: BatteryHistory(), now: now, calendar: copenhagen))
        #expect(forecast.runsOut == nil)
        #expect(abs(forecast.timeLeft.likely - 40 * 3600) <= 15 * 60)
        // And far past the 48 hours it works out step by step, it carries on at the last pace.
        let idle = try #require(
            ForecastModel.forecast(
                snapshot: onBattery(100, minutesLeft: 100 * 60), profile: emptyProfile(now: now), history: BatteryHistory(), now: now, calendar: copenhagen))
        #expect(abs(idle.timeLeft.likely - 100 * 3600) <= 15 * 60)
    }

    @Test func rangesRoundAndCollapse() {
        // Within a quarter of an hour: sure.
        #expect(BatteryForecast.TimeLeft(likely: 3600, shortest: 3300, longest: 3900).range == nil)
        // An eighth of a long time is sure too.
        #expect(BatteryForecast.TimeLeft(likely: 8 * 3600, shortest: 7.6 * 3600, longest: 8.4 * 3600).isSure)
        // 4:07–5:23 shows as 4:10–5:20.
        let minute: TimeInterval = 60
        let range = BatteryForecast.TimeLeft(likely: 285 * minute, shortest: 247 * minute, longest: 323 * minute).range
        #expect(range?.lowerBound == 250 * minute)
        #expect(range?.upperBound == 320 * minute)
        // Under two hours, five minutes: 0:47–1:13 shows as 0:45–1:15.
        let short = BatteryForecast.TimeLeft(likely: 60 * minute, shortest: 47 * minute, longest: 73 * minute).range
        #expect(short?.lowerBound == 45 * minute)
        #expect(short?.upperBound == 75 * minute)
        // Shown with an en dash, like the clock.
        #expect(TimeFormat.range(250 * minute...320 * minute) == "4:10\u{2013}5:20")
        #expect(TimeFormat.range(45 * minute...75 * minute) == "0:45\u{2013}1:15")
        // The likely time always sits inside.
        let odd = BatteryForecast.TimeLeft(likely: 3600, shortest: 4000, longest: 3000)
        #expect(odd.shortest <= odd.likely && odd.likely <= odd.longest)
    }
}

// MARK: - Apps: what they draw while running, and the one that sets the pace

struct AppDrawTests {
    /// Three days: each with an hour of Xcode (the Mac at 20 W) and two of Safari alone (the Mac at 8 W).
    private func workdays(now: Date) -> UsageProfile {
        var profile = emptyProfile(now: now)
        for day in 0..<3 {
            useHour(&profile, day: day, hour: 9, drained: 18, joules: [xcode.key: 36_000, safari.key: 3600], watts: 20)
            useHour(&profile, day: day, hour: 10, drained: 7, joules: [safari.key: 7200], watts: 8)
            useHour(&profile, day: day, hour: 11, drained: 7, joules: [safari.key: 7200], watts: 8)
        }
        return profile
    }

    @Test func drawWhileRunningCountsOnlyTheHoursItRan() throws {
        let now = at(day: 3, hour: 0)
        let draws = workdays(now: now).appDraws(since: at(day: 0, hour: 0), calendar: copenhagen)
        let xcodeDraw = try #require(draws[xcode.key])
        #expect(xcodeDraw.runningSeconds == 3 * 3600)
        #expect(abs((xcodeDraw.watts ?? 0) - 10) < 0.01)
        #expect(abs((xcodeDraw.macWatts ?? 0) - 20) < 0.01)
        #expect(xcodeDraw.days == 3)
        let safariDraw = try #require(draws[safari.key])
        // 3 × (1 + 2 + 2) Wh over 9 hours.
        #expect(safariDraw.runningSeconds == 9 * 3600)
        #expect(abs((safariDraw.watts ?? 0) - 5.0 / 3) < 0.01)
    }

    @Test func theReportComparesAppsFairly() throws {
        let now = at(day: 3, hour: 0)
        let report = workdays(now: now).report(from: at(day: 0, hour: 0), to: now, granularity: .day, calendar: copenhagen)
        let xcodeApp = try #require(report.app(xcode.key))
        let safariApp = try #require(report.app(safari.key))
        // Safari used more in all, but Xcode draws far more while it runs.
        #expect(abs((xcodeApp.runningWatts ?? 0) - 10) < 0.01)
        #expect((safariApp.runningWatts ?? 0) < 2)
        let page = try #require(workdays(now: now).appReport(for: xcode.key, from: at(day: 0, hour: 0), to: now, granularity: .day, calendar: copenhagen))
        #expect(page.runningSeconds == 3 * 3600)
        #expect(abs((page.runningWatts ?? 0) - 10) < 0.01)
    }

    @Test func aShortRunSaysNothingYet() {
        let draw = AppDraw(key: "x", runningSeconds: 20 * 60, joules: 1000, macJoules: 10_000, macSeconds: 20 * 60, days: 1)
        #expect(draw.watts == nil)
        #expect(draw.macWatts == nil)
    }

    @Test func theHeaviestKnownOpenAppSetsThePace() throws {
        let now = at(day: 3, hour: 0)
        let profile = workdays(now: now)
        let since = at(day: 0, hour: 0)
        let draws = profile.appDraws(since: since, calendar: copenhagen)
        let usual = try #require(profile.averageWatts(since: since))
        let rate = 100 / (60 * 3600.0)  // a 60 Wh battery
        let session = try #require(
            AppSession.choose(open: [safari.key, xcode.key, "com.apple.finder"], draws: draws, apps: profile.apps, usualWatts: usual, pointsPerJoule: rate))
        #expect(session.app == xcode)
        #expect(abs(session.macWatts - 20) < 0.01)
        // 20 W of a 60 Wh battery is a third of it an hour.
        #expect(abs(session.pointsPerHour - 100.0 / 3) < 0.1)
        // Safari alone runs every hour, so the Mac with it is the Mac as usual: nothing to say.
        #expect(AppSession.choose(open: [safari.key], draws: draws, apps: profile.apps, usualWatts: usual, pointsPerJoule: rate) == nil)
        // Without the battery's rate, there's no pace to turn it into.
        #expect(AppSession.choose(open: [xcode.key], draws: draws, apps: profile.apps, usualWatts: usual, pointsPerJoule: nil) == nil)
    }

    @Test func anOpenAppShortensTheForecast() throws {
        let now = at(day: 3, hour: 9)
        let session = AppSession(app: xcode, macWatts: 20, pointsPerHour: 30)
        // The last few minutes were quiet: 10 points an hour.
        let snapshot = onBattery(60, minutesLeft: 6 * 60)
        let plain = try #require(
            ForecastModel.forecast(snapshot: snapshot, profile: emptyProfile(now: now), history: BatteryHistory(), now: now, calendar: copenhagen))
        let withXcode = try #require(
            ForecastModel.forecast(
                snapshot: snapshot, profile: emptyProfile(now: now), history: BatteryHistory(), now: now, calendar: copenhagen, session: session))
        #expect(withXcode.session == session)
        #expect(withXcode.timeLeft.likely < plain.timeLeft.likely - 1.5 * 3600)
        // Quiet now and busy with Xcode can't both be sure: it's a range from one to the other.
        #expect(withXcode.timeLeft.range != nil)
        #expect(withXcode.timeLeft.longest > withXcode.timeLeft.likely)
    }
}

// MARK: - Where the battery went: one ledger, adding up

struct BatteryLedgerTests {
    /// A 60 Wh battery: a joule is 100 / 216,000 of a percent.
    static let rate = 100 / (60 * 3600.0)

    /// A profile whose rate is `rate`: hours on battery where the apps and the Mac use exactly what the level dropped.
    private func profile(now: Date) -> UsageProfile {
        var profile = emptyProfile(now: now)
        // 10 W for an hour is 36,000 J: at 60 Wh, 16.67 points. Use whole points: 18 W for an hour is 30 points.
        for day in 0..<3 {
            useHour(&profile, day: day, hour: 9, drained: 30, joules: [xcode.key: 32_400, safari.key: 10_800], watts: 18)
            useHour(&profile, day: day, hour: 10, drained: 30, joules: [safari.key: 21_600], watts: 18)
        }
        return profile
    }

    @Test func thePartsAddUpToTheBatteryUsed() throws {
        let now = at(day: 3, hour: 0)
        let profile = profile(now: now)
        #expect(abs((profile.pointsPerJoule ?? 0) - Self.rate) / Self.rate < 0.001)
        let ledger = profile.ledger(from: at(day: 0, hour: 0), to: now)
        #expect(ledger.drained == 180)
        let apps = ledger.apps.compactMap(\.points).reduce(0, +)
        let total = apps + (ledger.systemPoints ?? 0) + (ledger.asleepPoints ?? 0)
        #expect(abs(total - ledger.drained) < 0.001)
        // Xcode: 3 × 32,400 J. Display & System: 18 W less the apps, over the two hours each day.
        #expect(abs((ledger.app(xcode.key)?.points ?? 0) - 97_200 * Self.rate) < 0.001)
        #expect(abs((ledger.systemPoints ?? 0) - 3 * (2 * 64_800 - 64_800) * Self.rate) < 0.001)
        #expect((ledger.asleepPoints ?? 1) < 0.001)
    }

    @Test func sleepIsWhatTheAwakeMacDoesntAccountFor() throws {
        let now = at(day: 4, hour: 0)
        var profile = profile(now: now)
        // A night asleep on battery: the level drops 4 points over six hours, with no samples.
        profile.record(level: .init(date: at(day: 3, hour: 0), percentage: 60, isPluggedIn: false))
        profile.record(level: .init(date: at(day: 3, hour: 6), percentage: 56, isPluggedIn: false))
        let night = profile.ledger(from: at(day: 3, hour: 0), to: now)
        #expect(abs((night.asleepPoints ?? 0) - 4) < 0.001)
        #expect(night.apps.isEmpty)
        let all = profile.ledger(from: at(day: 0, hour: 0), to: now)
        let total = all.apps.compactMap(\.points).reduce(0, +) + (all.systemPoints ?? 0) + (all.asleepPoints ?? 0)
        #expect(abs(total - all.drained) < 0.001)
    }

    @Test func moreThanTheBatteryUsedIsFittedToIt() throws {
        let now = at(day: 1, hour: 0)
        var profile = profile(now: now)
        // A day using twice the energy for its drop: the rate is halved there, and nothing's left for sleep.
        useHour(&profile, day: 0, hour: 14, drained: 15, joules: [xcode.key: 40_000], watts: 18)
        let ledger = profile.ledger(from: at(day: 0, hour: 14), to: at(day: 0, hour: 15))
        let rate = try #require(ledger.rate)
        #expect(rate < Self.rate)
        let total = (ledger.appPoints ?? 0) + (ledger.systemPoints ?? 0)
        #expect(abs(total - 15) < 0.001)
        #expect(ledger.asleepPoints == 0)
    }

    @Test func everyViewOfTheSameTimeAgrees() throws {
        let now = at(day: 3, hour: 0)
        let profile = profile(now: now)
        let start = at(day: 0, hour: 0)
        let ledger = profile.ledger(from: start, to: now)
        let report = profile.report(from: start, to: now, granularity: .day, calendar: copenhagen)
        let page = try #require(profile.appReport(for: xcode.key, from: start, to: now, granularity: .day, calendar: copenhagen))
        let row = try #require(report.app(xcode.key))
        // The list, the ledger and the app's page say the same.
        #expect(row.points == ledger.app(xcode.key)?.points)
        #expect(page.points == row.points)
        #expect(report.ledger == ledger)
        // And its days add up to it.
        let days = page.periods.compactMap(\.points).reduce(0, +)
        #expect(abs(days - (page.points ?? 0)) < 0.000_1)
        // A day picked on its own says what that day's bar says, when nothing needed fitting.
        let day = profile.report(from: at(day: 1, hour: 0), to: at(day: 2, hour: 0), granularity: .hour, calendar: copenhagen)
        let bar = try #require(page.periods.first { $0.start == at(day: 1, hour: 0) })
        #expect(abs((day.app(xcode.key)?.points ?? 0) - (bar.points ?? 0)) < 0.000_1)
    }

    @Test func theWeekSummarySaysWhatTheReportSays() throws {
        let now = at(day: 3, hour: 0)
        let profile = profile(now: now)
        let summary = try #require(profile.weeklySummary(forWeekContaining: at(day: 1, hour: 0), now: now, calendar: copenhagen))
        let report = profile.report(from: monday, to: now, granularity: .day, calendar: copenhagen)
        #expect(summary.topApps.first?.points == report.app(summary.topApps.first?.id ?? "")?.points)
    }

    @Test func aStretchStartingMidHourCountsThatPart() {
        let now = at(day: 3, hour: 0)
        let profile = profile(now: now)
        let whole = profile.ledger(from: at(day: 2, hour: 9), to: at(day: 2, hour: 10))
        let half = profile.ledger(from: at(day: 2, hour: 9.5), to: at(day: 2, hour: 10))
        #expect(abs(half.drained - whole.drained / 2) < 0.001)
        #expect(abs((half.app(xcode.key)?.joules ?? 0) - (whole.app(xcode.key)?.joules ?? 0) / 2) < 0.001)
    }

    @Test func appsReadAboveTheMacLeaveNothingForTheRest() {
        var profile = emptyProfile(now: at(day: 1, hour: 0))
        useHour(&profile, day: 0, hour: 9, drained: 10, joules: [xcode.key: 50_000], watts: 10)
        let ledger = profile.ledger(from: at(day: 0, hour: 0), to: at(day: 1, hour: 0))
        #expect(ledger.systemJoules == 0)
        #expect(ledger.appShare == 1)
    }

    @Test func withoutARateThereAreSharesButNoPoints() {
        var profile = emptyProfile(now: at(day: 1, hour: 0))
        // Ten minutes isn't enough to know what a joule is worth.
        profile.record(
            BatteryHistory.EnergySample(date: at(day: 0, hour: 9), seconds: 600, joules: [xcode.key: 600, safari.key: 200], systemWatts: 5),
            apps: knownApps)
        let ledger = profile.ledger(from: at(day: 0, hour: 0), to: at(day: 1, hour: 0))
        #expect(ledger.rate == nil)
        #expect(ledger.app(xcode.key)?.points == nil)
        #expect(ledger.app(xcode.key)?.share == 0.75)
    }
}

// MARK: - Time to full

struct ChargeTimeTests {
    /// A charge from `from` to `to`, plugged in at `start`, a percent every `pace(level)` seconds. Returns the readings
    /// and when it got there.
    private func charge(
        _ history: inout BatteryHistory, from: Int, to: Int, start: Date, pace: (Int) -> TimeInterval
    ) -> Date {
        history.record(onBattery(from, minutesLeft: 60), at: start.addingTimeInterval(-60))
        history.record(charging(from), at: start)
        // Plugged in partway through a percent.
        var date = start.addingTimeInterval(pace(from) / 3)
        for level in (from + 1)...to {
            history.record(charging(level), at: date)
            date = date.addingTimeInterval(pace(level))
        }
        return date.addingTimeInterval(-pace(to))
    }

    @Test func stepsLeaveOutThePartialFirstPercentAndGaps() {
        let start = at(day: 0, hour: 9)
        let levels: [BatteryHistory.LevelPoint] = [
            .init(date: start, percentage: 40, isPluggedIn: false),
            .init(date: start.addingTimeInterval(60), percentage: 40, isPluggedIn: true),
            .init(date: start.addingTimeInterval(90), percentage: 41, isPluggedIn: true),  // partial
            .init(date: start.addingTimeInterval(180), percentage: 42, isPluggedIn: true),  // 90 s
            .init(date: start.addingTimeInterval(270), percentage: 43, isPluggedIn: true),  // 90 s
            .init(date: start.addingTimeInterval(3000), percentage: 44, isPluggedIn: true),  // asleep
            .init(date: start.addingTimeInterval(3090), percentage: 46, isPluggedIn: true),  // two at once
            .init(date: start.addingTimeInterval(3180), percentage: 47, isPluggedIn: true),  // 90 s
            .init(date: start.addingTimeInterval(3300), percentage: 47, isPluggedIn: false),
        ]
        let stretches = ChargeCurve.steps(in: levels)
        #expect(stretches.count == 1)
        #expect(stretches.first?.map(\.level) == [41, 42, 46])
        #expect(stretches.first?.allSatisfy { $0.seconds == 90 } == true)
    }

    @Test func learnsHowThisBatterySlowsDown() {
        var history = BatteryHistory()
        var curve = ChargeCurve()
        // Fast to 85, then three times as slow: a minute a percent, then three.
        let pace: (Int) -> TimeInterval = { $0 < 85 ? 60 : 180 }
        let end = charge(&history, from: 30, to: 100, start: at(day: 0, hour: 9), pace: pace)
        curve.learn(from: history.levels)
        #expect(!curve.isLearned)
        // Seen once: halfway between this battery and a typical one.
        #expect(abs(curve.slowness(at: 92) - (3 + ChargeCurve.typical[18]) / 2) < 0.01)
        // Learning again from the same readings changes nothing.
        let once = curve
        curve.learn(from: history.levels)
        #expect(curve == once)
        // A second charge, and it's trusted.
        var second = BatteryHistory()
        _ = charge(&second, from: 30, to: 100, start: end.addingTimeInterval(4 * 3600), pace: pace)
        curve.learn(from: second.levels)
        #expect(curve.isLearned)
        #expect(abs(curve.slowness(at: 92) - 3) < 0.01)
        #expect(abs(curve.slowness(at: 50) - 1) < 0.01)
        #expect(abs(curve.slowness(at: 82) - 1) < 0.01)
    }

    @Test func aChargeStartedHighStillLearnsNothingWithoutAPace() {
        var history = BatteryHistory()
        var curve = ChargeCurve()
        _ = charge(&history, from: 85, to: 100, start: at(day: 0, hour: 9)) { _ in 180 }
        curve.learn(from: history.levels)
        // No percents at full speed to compare with: nothing learned, but nothing learned twice later either.
        #expect(curve.charges.allSatisfy { $0 == 0 })
        #expect(curve.learnedUntil != nil)
    }

    @Test func timeToFullCountsTheSlowEnd() throws {
        var history = BatteryHistory()
        let start = at(day: 0, hour: 9)
        // A minute a percent so far, from 40 to 50.
        let reached = charge(&history, from: 40, to: 50, start: start) { _ in 60 }
        let estimate = try #require(
            ChargeTimeModel.estimate(snapshot: charging(50, minutesLeft: 30), history: history, curve: ChargeCurve(), now: reached))
        #expect(estimate.basis == .thisCharge)
        #expect(estimate.target == 100)
        // 30 percents to 80 at a minute each; the last 20 at the typical curve's slowness.
        let slowEnd = (80..<100).reduce(0.0) { $0 + ChargeCurve.typical[$1 / 5] * 60 }
        #expect(abs(estimate.toTarget - (30 * 60 + slowEnd)) <= 60)
        let slows = try #require(estimate.slowsAt)
        #expect(slows.level == 80)
        #expect(abs(slows.time - 30 * 60) <= 60)
        #expect(!estimate.isLearned)
    }

    @Test func aChargeLimitIsTheTarget() throws {
        var history = BatteryHistory()
        let reached = charge(&history, from: 60, to: 70, start: at(day: 0, hour: 9)) { _ in 60 }
        let estimate = try #require(
            ChargeTimeModel.estimate(snapshot: charging(70, target: 85), history: history, curve: ChargeCurve(), now: reached))
        #expect(estimate.target == 85)
        // 10 at a minute, 5 at the typical 1.4.
        #expect(abs(estimate.toTarget - (10 * 60 + 5 * 84)) <= 60)
        // Barely slower at the end: no "80% in" on the way.
        #expect(estimate.slowsAt == nil)
        // Not at the limit, and nothing below it: not charging.
        #expect(ChargeTimeModel.estimate(snapshot: charging(85, target: 85), history: history, curve: ChargeCurve(), now: reached) == nil)
        #expect(ChargeTimeModel.estimate(snapshot: onBattery(70, minutesLeft: 60), history: history, curve: ChargeCurve(), now: reached) == nil)
    }

    @Test func justPluggedInItSharesOutMacOSsTime() throws {
        var history = BatteryHistory()
        let now = at(day: 0, hour: 9)
        history.record(onBattery(40, minutesLeft: 60), at: now.addingTimeInterval(-120))
        history.record(charging(40), at: now.addingTimeInterval(-60))
        let estimate = try #require(
            ChargeTimeModel.estimate(snapshot: charging(40, minutesLeft: 90), history: history, curve: ChargeCurve(), now: now))
        #expect(estimate.basis == .macOS)
        #expect(abs(estimate.toTarget - 90 * 60) <= 60)
        // And still says when it should reach 80%: before the slow part.
        let slows = try #require(estimate.slowsAt)
        #expect(slows.time < estimate.toTarget * 0.7)
        // Without macOS's time either: nothing to go on.
        #expect(ChargeTimeModel.estimate(snapshot: charging(40), history: history, curve: ChargeCurve(), now: now) == nil)
    }

    @Test func aStalledPercentSlowsThePace() throws {
        var history = BatteryHistory()
        let reached = charge(&history, from: 40, to: 50, start: at(day: 0, hour: 9)) { _ in 60 }
        let onTime = try #require(ChargeTimeModel.estimate(snapshot: charging(50), history: history, curve: ChargeCurve(), now: reached))
        // Ten minutes on this percent, where a minute was usual: it's charging far slower now.
        let stalled = try #require(
            ChargeTimeModel.estimate(snapshot: charging(50), history: history, curve: ChargeCurve(), now: reached.addingTimeInterval(10 * 60)))
        #expect(stalled.toTarget > onTime.toTarget * 5)
    }

    @Test func theCurveSurvivesBeingSaved() throws {
        var history = BatteryHistory()
        var curve = ChargeCurve()
        _ = charge(&history, from: 30, to: 100, start: at(day: 0, hour: 9)) { $0 < 85 ? 60 : 180 }
        curve.learn(from: history.levels)
        let url = FileManager.default.temporaryDirectory.appending(path: "ChargeCurve-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try curve.save(to: url)
        #expect(ChargeCurve.load(from: url) == curve)
        #expect(ChargeCurve.load(from: url.appending(path: "missing")) == ChargeCurve())
    }
}
