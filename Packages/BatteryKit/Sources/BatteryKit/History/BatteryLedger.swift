import Foundation

/// Where the battery went over a stretch of time: each app, Display & System, and what went while the Mac was asleep,
/// adding up to the battery used in that time, the level's own drop.
///
/// It's the one place app energy becomes "% of battery". Every list, bar, card, summary and widget that says how
/// much of the battery an app used reads it, so the same app over the same time says the same everywhere, an app's
/// days add up to its week, and the rows under a "Battery Used" figure add up to it.
///
/// - Apps: the energy each used, from the samples taken every few minutes on battery.
/// - Display & System: the rest of the Mac's energy while awake (its power draw, less the apps): the screen, Wi‑Fi and
///   the other hardware, macOS's own work, and apps too small to list.
/// - While Asleep: the battery used that isn't either: the Mac asleep, or not measured (WatchMyBattery not running).
///
/// Energy becomes battery at this Mac's own rate (``UsageProfile/pointsPerJoule``), unless the stretch's battery used
/// says the awake part can't have been that much: then at the rate that makes it fit exactly, with nothing asleep.
public struct BatteryLedger: Sendable, Equatable {
    /// An app's part.
    public struct App: Sendable, Equatable, Identifiable {
        public let app: BatteryHistory.AppIdentity
        public let joules: Double
        /// Its share of what all the apps used, 0–1.
        public let share: Double
        /// Percentage points of the battery; `nil` until this Mac's rate is known.
        public let points: Double?

        public var id: String { app.key }
    }

    /// Percentage points used on battery: the level's drop, the whole stretch's battery used.
    public let drained: Double
    /// Every app that used energy, most first.
    public let apps: [App]
    /// What all the apps used.
    public let appJoules: Double
    /// The rest of the Mac's energy while awake.
    public let systemJoules: Double
    /// Percentage points per joule in this stretch; `nil` until this Mac's rate is known.
    public let rate: Double?
    /// Time on battery, and how much of it the samples cover.
    public let batterySeconds: Double
    public let sampledSeconds: Double

    /// Display & System, in percentage points.
    public var systemPoints: Double? { rate.map { systemJoules * $0 } }
    /// All the apps together, in percentage points.
    public var appPoints: Double? { rate.map { appJoules * $0 } }
    /// The Mac asleep, or not measured, in percentage points: what's left of the battery used.
    public var asleepPoints: Double? { rate.map { max(drained - (appJoules + systemJoules) * $0, 0) } }
    /// The share of the Mac's energy while awake the apps account for, 0–1.
    public var appShare: Double? {
        let awake = appJoules + systemJoules
        return awake > 0 ? appJoules / awake : nil
    }

    /// Percentage points of the battery `joules` is in this stretch.
    public func points(_ joules: Double) -> Double? { rate.map { joules * $0 } }

    /// The app with this key, if it used anything.
    public func app(_ key: String) -> App? { apps.first { $0.id == key } }

    /// A stretch with less battery used than this is too short for its whole percents to say what a joule is worth:
    /// its rate isn't fitted to them.
    public static let minimumDrainedToFit = 3.0

    /// Adds up hours, or parts of them.
    struct Tally {
        var drained = 0.0
        var batterySeconds = 0.0
        var sampledSeconds = 0.0
        var appJoules: [String: Double] = [:]
        var systemJoules = 0.0

        /// `weight` of `hour` (0–1): the part of it inside the stretch.
        mutating func add(_ hour: UsageProfile.Hour, weight: Double = 1) {
            guard weight > 0 else { return }
            var apps = 0.0
            for (key, joules) in hour.appJoules where joules > 0 {
                appJoules[key, default: 0] += joules * weight
                apps += joules
            }
            add(hour, appsTotal: apps, weight: weight)
        }

        /// The hour whole, its apps (`appsTotal` of them together) counted by the caller: a report, which adds up
        /// every app already, and hands them over in ``ledger(appJoules:apps:rate:)``.
        mutating func add(_ hour: UsageProfile.Hour, appsTotal: Double, weight: Double = 1) {
            drained += Double(hour.drained) * weight
            batterySeconds += hour.batterySeconds * weight
            sampledSeconds += hour.sampledSeconds * weight
            systemJoules += Self.systemJoules(of: hour, apps: appsTotal) * weight
        }

        /// The Mac's energy while awake in `hour`, less the apps'. The Mac's draw is read with each sample, so it
        /// covers the measured part of the hour; when nearly all of it was (no sleep in it), a sample now and then
        /// without a reading is made up at the hour's average. A sample spanning sleep isn't, as most of it was asleep.
        /// Apps' readings adding up to more than the Mac's (they're read a moment apart) leave nothing, not less.
        static func systemJoules(of hour: UsageProfile.Hour, apps: Double) -> Double {
            guard hour.measuredSeconds > 0 else { return 0 }
            let mac =
                hour.measuredSeconds >= hour.sampledSeconds * 0.8
                ? hour.systemJoules * max(hour.sampledSeconds / hour.measuredSeconds, 1)
                : hour.systemJoules
            return max(mac - apps, 0)
        }

        func ledger(apps identities: [String: UsageProfile.App], rate base: Double?) -> BatteryLedger {
            ledger(appJoules: appJoules, apps: identities, rate: base)
        }

        func ledger(appJoules: [String: Double], apps identities: [String: UsageProfile.App], rate base: Double?) -> BatteryLedger {
            let all = appJoules.values.reduce(0, +)
            let awake = all + systemJoules
            var rate = base
            // More than the battery used can't have gone while awake: fit the rate to it.
            if let base, awake > 0, drained >= BatteryLedger.minimumDrainedToFit, awake * base > drained { rate = drained / awake }
            let apps =
                appJoules
                .compactMap { key, joules -> App? in
                    guard let known = identities[key] else { return nil }
                    return App(app: known.identity, joules: joules, share: all > 0 ? joules / all : 0, points: rate.map { joules * $0 })
                }
                .sorted { $0.joules != $1.joules ? $0.joules > $1.joules : $0.id < $1.id }
            return BatteryLedger(
                drained: drained, apps: apps, appJoules: all, systemJoules: systemJoules, rate: rate, batterySeconds: batterySeconds,
                sampledSeconds: sampledSeconds)
        }
    }
}

extension UsageProfile {
    /// Where the battery went from `start` to `end`: "the last 24 hours", say. The hour `start` falls in counts for
    /// the part of it after `start` (its readings are spread evenly over it); the hour `end` falls in counts whole,
    /// as an hour still under way only holds what's happened so far.
    public func ledger(from start: Date, to end: Date) -> BatteryLedger {
        var tally = BatteryLedger.Tally()
        for hour in hours(since: start) {
            guard hour.start < end else { break }
            let before = max(start.timeIntervalSince(hour.start), 0)
            tally.add(hour, weight: max(1 - before / 3600, 0))
        }
        return tally.ledger(apps: apps, rate: pointsPerJoule)
    }
}
