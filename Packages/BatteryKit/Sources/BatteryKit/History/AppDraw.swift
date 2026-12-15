import Foundation

/// What an app draws in the time it's actually running, and what the whole Mac draws then: "Chrome 2.1 W, Safari
/// 1.3 W", which compares apps fairly where their total use doesn't (an app open all day adds up more than a heavier
/// one opened for an hour).
///
/// "Running" is counted by the hour, from the hourly history: an hour an app used any energy in is an hour it ran,
/// for the part of the hour that was measured. That's what the history keeps, and it's fair to every app alike.
public struct AppDraw: Sendable, Equatable {
    public let key: String
    /// Measured time on battery in the hours it ran.
    public let runningSeconds: Double
    /// What it used over those hours.
    public let joules: Double
    /// The whole Mac's energy over the part of those hours with power readings, and how long that part was.
    public let macJoules: Double
    public let macSeconds: Double
    /// The calendar days it ran on.
    public let days: Int

    public init(key: String, runningSeconds: Double, joules: Double, macJoules: Double, macSeconds: Double, days: Int) {
        self.key = key
        self.runningSeconds = runningSeconds
        self.joules = joules
        self.macJoules = macJoules
        self.macSeconds = macSeconds
        self.days = days
    }

    /// Its own average draw while running; `nil` until it's run for ``minimumRunning``.
    public var watts: Double? { runningSeconds >= Self.minimumRunning ? joules / runningSeconds : nil }

    /// The whole Mac's average draw while it runs; `nil` without enough power readings then.
    public var macWatts: Double? { macSeconds >= Self.minimumRunning ? macJoules / macSeconds : nil }

    /// Less running time than this says little about what an app usually draws.
    public static let minimumRunning: TimeInterval = 30 * 60
}

extension UsageProfile {
    /// Every app's draw while running, from the hours since `start`, keyed by ``BatteryHistory/AppIdentity/key``.
    public func appDraws(since start: Date, calendar: Calendar = .current) -> [String: AppDraw] {
        struct Totals {
            var running = 0.0
            var joules = 0.0
            var macJoules = 0.0
            var macSeconds = 0.0
            var days = 0
            var lastDay = -1
        }
        var totals: [String: Totals] = [:]
        var day = -1
        var dayEnd = Date.distantPast
        for hour in hours(since: start) where hour.start >= start && hour.sampledSeconds > 0 {
            if hour.start >= dayEnd {
                day += 1
                let dayStart = calendar.startOfDay(for: hour.start)
                dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(24 * 3600)
            }
            for (key, joules) in hour.appJoules where joules > 0 {
                var entry = totals[key] ?? Totals()
                entry.running += hour.sampledSeconds
                entry.joules += joules
                entry.macJoules += hour.systemJoules
                entry.macSeconds += hour.measuredSeconds
                if entry.lastDay != day {
                    entry.lastDay = day
                    entry.days += 1
                }
                totals[key] = entry
            }
        }
        var draws: [String: AppDraw] = [:]
        draws.reserveCapacity(totals.count)
        for (key, entry) in totals {
            draws[key] = AppDraw(
                key: key, runningSeconds: entry.running, joules: entry.joules, macJoules: entry.macJoules, macSeconds: entry.macSeconds,
                days: entry.days)
        }
        return draws
    }

    /// The Mac's average draw on battery since `start`, over the time with power readings; `nil` without any.
    public func averageWatts(since start: Date) -> Double? {
        var joules = 0.0
        var seconds = 0.0
        for hour in hours(since: start) where hour.start >= start {
            joules += hour.systemJoules
            seconds += hour.measuredSeconds
        }
        return seconds >= 3600 ? joules / seconds : nil
    }
}

/// An open app that sets the pace: with it running, the Mac usually draws noticeably more (or less) than it does on
/// the whole. "With Xcode open, about 3:40 left", rather than just what the last few minutes say.
public struct AppSession: Sendable, Equatable {
    public let app: BatteryHistory.AppIdentity
    /// The Mac's usual draw while it runs.
    public let macWatts: Double
    /// The same, in percentage points of the battery an hour.
    public let pointsPerHour: Double

    public init(app: BatteryHistory.AppIdentity, macWatts: Double, pointsPerHour: Double) {
        self.app = app
        self.macWatts = macWatts
        self.pointsPerHour = pointsPerHour
    }

    /// The app among `open` (keys, ``BatteryHistory/AppIdentity/key``) that makes the most difference, when one does.
    ///
    /// Of the open apps the history knows well (run for ``minimumRunning`` on ``minimumDays`` days, with power
    /// readings), the one drawing the most itself, as the heaviest app is what sets the pace: Xcode, rather than the
    /// Finder that's always open. It counts only if the Mac's usual draw with it running is at least
    /// ``minimumDifference`` away from its usual draw overall; otherwise it changes nothing worth saying.
    ///
    /// - Parameters:
    ///   - draws: from ``UsageProfile/appDraws(since:calendar:)``, over the same weeks as `usualWatts`.
    ///   - usualWatts: the Mac's average draw on battery over those weeks.
    ///   - pointsPerJoule: this Mac's battery per joule (``UsageProfile/pointsPerJoule``), to turn watts into a pace.
    public static func choose(
        open: some Sequence<String>, draws: [String: AppDraw], apps: [String: UsageProfile.App], usualWatts: Double?, pointsPerJoule: Double?
    ) -> AppSession? {
        guard let usualWatts, usualWatts > 0, let pointsPerJoule, pointsPerJoule > 0 else { return nil }
        var best: (draw: AppDraw, watts: Double, macWatts: Double)?
        for key in Set(open) {
            guard let draw = draws[key], draw.runningSeconds >= minimumRunning, draw.days >= minimumDays, let watts = draw.watts,
                watts >= minimumAppWatts, let macWatts = draw.macWatts
            else { continue }
            if best.map({ watts > $0.watts || (watts == $0.watts && key < $0.draw.key) }) ?? true { best = (draw, watts, macWatts) }
        }
        guard let best, let app = apps[best.draw.key], abs(best.macWatts / usualWatts - 1) >= minimumDifference else { return nil }
        return AppSession(app: app.identity, macWatts: best.macWatts, pointsPerHour: best.macWatts * 3600 * pointsPerJoule)
    }

    public static let minimumRunning: TimeInterval = 2 * 3600
    public static let minimumDays = 2
    /// An app drawing less than this itself isn't what sets the Mac's pace.
    public static let minimumAppWatts = 0.3
    /// The Mac's draw with the app running has to differ from usual by at least this share.
    public static let minimumDifference = 0.1
}
