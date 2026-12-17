#if DEBUG
    import BatteryKit
    import Foundation

    /// Months of made-up history, for working on Settings › History without waiting months for a real one:
    /// `--pretend-history`, or the preview renderer. Weekdays at a desk with a few apps that each keep their own
    /// hours, quieter weekends, a little drift from week to week, and charging every night.
    enum PretendHistory {
        private struct Habit {
            let app: BatteryHistory.AppIdentity
            /// Its draw while running, in watts.
            let watts: Double
            /// The hours of the day it runs, as a weight from 0 (never) to 1.
            let hours: (Int) -> Double
            /// Runs at weekends too.
            let weekends: Bool
        }

        private static let habits: [Habit] = [
            Habit(
                app: .init(name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode"), watts: 3.4,
                hours: { (9...12).contains($0) ? 1 : (13...17).contains($0) ? 0.8 : 0 }, weekends: false),
            Habit(
                app: .init(name: "Safari", bundleIdentifier: "com.apple.Safari"), watts: 1.3, hours: { (8...23).contains($0) ? 0.7 : 0 },
                weekends: true),
            Habit(
                app: .init(name: "Music", bundleIdentifier: "com.apple.Music"), watts: 0.9, hours: { (18...23).contains($0) ? 1 : 0.15 },
                weekends: true),
            Habit(
                app: .init(name: "Messages", bundleIdentifier: "com.apple.MobileSMS"), watts: 0.35, hours: { (8...22).contains($0) ? 0.6 : 0 },
                weekends: true),
            Habit(
                app: .init(name: "Mail", bundleIdentifier: "com.apple.mail"), watts: 0.4, hours: { (8...10).contains($0) ? 1 : 0.3 },
                weekends: false),
            Habit(
                app: .init(name: "Photos", bundleIdentifier: "com.apple.Photos"), watts: 2.2, hours: { (19...21).contains($0) ? 0.6 : 0 },
                weekends: true),
            Habit(
                app: .init(name: "Notes", bundleIdentifier: "com.apple.Notes"), watts: 0.2, hours: { (9...18).contains($0) ? 0.5 : 0 },
                weekends: false),
            Habit(
                app: .init(name: "Terminal", bundleIdentifier: "com.apple.Terminal"), watts: 0.6, hours: { (10...16).contains($0) ? 0.7 : 0 },
                weekends: false),
            Habit(
                app: .init(name: "Calendar", bundleIdentifier: "com.apple.iCal"), watts: 0.15, hours: { (8...9).contains($0) ? 1 : 0.1 },
                weekends: false),
            Habit(
                app: .init(name: "Preview", bundleIdentifier: "com.apple.Preview"), watts: 0.5, hours: { (14...16).contains($0) ? 0.5 : 0 },
                weekends: false),
        ]

        /// `days` of history ending now: the profile for all of them, and the last day in full.
        static func make(days: Int = 120, now: Date = Date()) -> (history: BatteryHistory, profile: UsageProfile) {
            var profile = UsageProfile(hours: [], apps: [:], lastLevel: nil, now: now, retention: 366 * 24 * 3600)
            var history = BatteryHistory()
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: now)
            // The same made-up months every time.
            var random = SplitMix(seed: 2026)
            let dayStartOfHistory = now.addingTimeInterval(-BatteryHistory.retention)

            for offset in (0..<days).reversed() {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
                let weekend = calendar.isDateInWeekend(day)
                // Some days stay plugged in.
                guard random.next() > (weekend ? 0.45 : 0.12) else { continue }
                // Xcode slowly grows hungrier, so its trend shows.
                let drift = 1 + Double(days - offset) / Double(days) * 0.4
                let unplug = (weekend ? 10.0 : 8.0) + random.next() * 2
                let plugIn = min(unplug + (weekend ? 3 : 5) + random.next() * 5, 23.5)
                var level = 100
                var cursor = day.addingTimeInterval(unplug * 3600)
                let end = day.addingTimeInterval(plugIn * 3600)
                guard cursor < now else { continue }

                func recordLevel(_ percentage: Int, pluggedIn: Bool, at date: Date) {
                    let point = BatteryHistory.LevelPoint(date: date, percentage: percentage, isPluggedIn: pluggedIn)
                    profile.record(level: point)
                    if date >= dayStartOfHistory {
                        history.record(
                            BatterySnapshot(
                                percentage: percentage, powerSource: pluggedIn ? .powerAdapter : .battery,
                                chargeState: pluggedIn ? .charging : .discharging, timeRemaining: nil), at: date)
                    }
                }

                recordLevel(100, pluggedIn: true, at: cursor.addingTimeInterval(-60))
                recordLevel(100, pluggedIn: false, at: cursor)
                var used = 0.0
                while cursor < end, cursor.addingTimeInterval(300) <= now {
                    let next = cursor.addingTimeInterval(300)
                    let hour = calendar.component(.hour, from: cursor)
                    var joules: [BatteryHistory.AppIdentity: Double] = [:]
                    for habit in habits where !weekend || habit.weekends {
                        let weight = habit.hours(hour) * (0.6 + random.next() * 0.8)
                        guard weight > 0.05 else { continue }
                        let watts = habit.watts * weight * (habit.app.name == "Xcode" ? drift : 1)
                        joules[habit.app] = watts * 300
                    }
                    let appWatts = joules.values.reduce(0, +) / 300
                    let systemWatts = 3 + appWatts
                    let sample = BatteryHistory.EnergySample(
                        date: next, seconds: 300, joules: Dictionary(uniqueKeysWithValues: joules.map { ($0.key.key, $0.value) }),
                        systemWatts: systemWatts)
                    let identities = Dictionary(uniqueKeysWithValues: joules.keys.map { ($0.key, $0) })
                    profile.record(sample, apps: identities)
                    if next >= dayStartOfHistory {
                        history.record(joules: joules, seconds: 300, systemWatts: systemWatts, at: next)
                    }
                    // A 100 Wh battery.
                    used += systemWatts * 300 / 3600 / 100 * 100
                    if Int(used) > 100 - level, level > 5 {
                        level = max(100 - Int(used), 5)
                        recordLevel(level, pluggedIn: false, at: next)
                    }
                    cursor = next
                }
                if cursor < now { recordLevel(level, pluggedIn: true, at: cursor) }
            }
            return (history, profile)
        }

        /// A tiny repeatable random number generator: 0..<1.
        /// Vitals to go with ``make(days:now:)``: on battery at a desk through the working day, warm while charging in the
        /// evening, resting on the charger at night, and a battery wearing a little as the cycles add up.
        /// A charge curve learned from a few made-up charges: full speed to 80%, then a little slower than typical.
        static func makeChargeCurve(now: Date = Date()) -> ChargeCurve {
            var curve = ChargeCurve()
            for charge in 0..<3 {
                let start = now.addingTimeInterval(Double(charge - 3) * 24 * 3600)
                var levels = [BatteryHistory.LevelPoint(date: start, percentage: 25, isPluggedIn: false)]
                var date = start.addingTimeInterval(60)
                levels.append(.init(date: date, percentage: 25, isPluggedIn: true))
                for level in 26...100 {
                    let slowness = level <= 80 ? 1 : level <= 90 ? 1.8 : level <= 95 ? 3 : 4.6
                    date = date.addingTimeInterval(70 * slowness)
                    levels.append(.init(date: date, percentage: level, isPluggedIn: true))
                }
                curve.learn(from: levels)
            }
            return curve
        }

        static func makeVitals(days: Int = 120, now: Date = Date()) -> BatteryVitals {
            var vitals = BatteryVitals(retention: 366 * 24 * 3600, now: now)
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: now)
            var random = SplitMix(seed: 4711)
            var level = 100.0
            var wasHolding = false
            for dayIndex in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: dayIndex - days + 1, to: today) else { continue }
                let isWeekend = calendar.isDateInWeekend(day)
                let worn = Double(dayIndex) / Double(days)
                for hour in 0..<24 {
                    for minute in stride(from: 2, to: 60, by: 5) {
                        guard let date = calendar.date(byAdding: .minute, value: hour * 60 + minute, to: day), date <= now else { continue }
                        let onBattery = isWeekend ? (11...16).contains(hour) : (9...17).contains(hour)
                        // A charge limit of 80% on weekdays; at the weekend it charges all the way and sits full.
                        let target = isWeekend ? 100.0 : 80
                        let charging = !onBattery && level < target - 0.5
                        let busy = onBattery ? 6 + random.next() * (isWeekend ? 5 : 9) : 4 + random.next() * 3
                        let batteryWatts: Double
                        let charger: Double?
                        if onBattery {
                            batteryWatts = -busy
                            charger = nil
                            level = max(level - busy / 12, 8)
                        } else if charging {
                            let rate = level < 80 ? 45 + random.next() * 15 : 12 + random.next() * 6
                            batteryWatts = rate
                            charger = rate + busy
                            level = min(level + rate / 18, target)
                        } else {
                            batteryWatts = 0
                            charger = busy
                        }
                        let temperature =
                            28 + (onBattery ? busy * 0.45 : 0) + (charging ? max(batteryWatts - 10, 0) * 0.17 : 0) + random.next() * 1.5
                            + (isWeekend ? -0.5 : 0)
                        let reading = VitalsReading(
                            temperature: temperature, voltage: 11.4 + level / 100 * 1.6 + (charging ? 0.15 : 0) - random.next() * 0.05,
                            batteryWatts: batteryWatts, systemWatts: busy, chargerWatts: charger, percentage: Int(level.rounded()),
                            isPluggedIn: !onBattery, isHolding: !onBattery && !charging, reachedLimit: !onBattery && !charging && !wasHolding)
                        wasHolding = !onBattery && !charging
                        vitals.record(reading, at: date, calendar: calendar)
                    }
                }
                let health = BatteryHealth(
                    condition: .normal, maximumCapacity: ((0.97 - worn * 0.03) * 100).rounded() / 100, cycleCount: 212 + dayIndex * 7 / 10)
                vitals.record(health: health, at: day.addingTimeInterval(9 * 3600), calendar: calendar)
            }
            return vitals
        }

        /// The longevity log to go with ``makeVitals(days:now:)``: a 72 Wh battery wearing like its health days, its
        /// cells a little apart and its resistance creeping up, and a discharge or two on most days.
        static func makeLongevity(days: Int = 120, now: Date = Date()) -> LongevityLog {
            var log = LongevityLog()
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: now)
            var random = SplitMix(seed: 1213)
            let design = 6249
            for dayIndex in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: dayIndex - days + 1, to: today) else { continue }
                let worn = Double(dayIndex) / Double(days)
                let nominal = Int(Double(design) * (0.97 - worn * 0.03))
                // Readings through the day: the pack at rest now and then, and a load jumping for the resistance.
                for reading in 0..<12 {
                    let date = day.addingTimeInterval(Double(8 * 3600 + reading * 1800))
                    guard date <= now else { continue }
                    let gap = 0.006 + worn * 0.004 + random.next() * 0.004
                    let cells = [3.80, 3.80 + gap, 3.80 + gap * 0.4]
                    let pack = BatteryPack(
                        designCapacity: design, nominalCapacity: nominal, fullChargeCapacity: nominal - 140, cellVoltages: cells,
                        gaugeResistances: Array(repeating: 88 + worn * 10 + random.next() * 3, count: 3))
                    log.record(pack, current: reading.isMultiple(of: 3) ? 0.1 : -1.2, at: date)
                    let resistance = 0.105 + worn * 0.012 + (random.next() - 0.5) * 0.01
                    let base = 11.4 + random.next() * 0.2
                    log.record(ResistanceEstimate.Sample(date: date, voltage: base, current: -0.6, level: 60, temperature: 31))
                    log.record(
                        ResistanceEstimate.Sample(
                            date: date.addingTimeInterval(240), voltage: base - resistance * 1.4, current: -2.0, level: 60, temperature: 31))
                }
                // Weekdays off the charger from nine; a shorter run in the evening some days.
                guard !calendar.isDateInWeekend(day) else { continue }
                let morning = 80 - Int(random.next() * 6)
                let runs = [(9.0, morning, morning - 20 - Int(random.next() * 45)), (19.0, 80, 80 - Int(random.next() * 30))]
                for (hour, from, to) in runs where random.next() > 0.25 {
                    let start = day.addingTimeInterval(hour * 3600)
                    guard start < now else { continue }
                    log.track(level: from, isPluggedIn: false, at: start)
                    log.track(level: max(to, 4), isPluggedIn: false, at: start.addingTimeInterval(3 * 3600))
                    log.track(level: max(to, 4), isPluggedIn: true, at: start.addingTimeInterval(3 * 3600 + 60))
                }
            }
            return log
        }

        /// A week of hidden drain: helpers of every kind, a chatty app, a few that kept the Mac awake, and the drain at rest.
        static func makeHiddenDrain(now: Date = Date()) -> HiddenDrainLog {
            typealias Program = HiddenDrainLog.Program
            func helper(_ name: String, _ kind: HelperOrigin.Kind, by app: String?, _ identifier: String?, joules: Double, wakeups: Int?) -> Program {
                Program(
                    name: name, path: "/Library/Application Support/\(name)/\(name)",
                    origin: HelperOrigin(kind: kind, appName: app, appBundleIdentifier: identifier, label: "com.example.\(name)"), joules: joules,
                    seconds: 4 * 3600, wakeups: wakeups)
            }
            func app(_ name: String, _ identifier: String, watts: Double, perSecond: Double) -> Program {
                let seconds = 4.0 * 3600
                return Program(name: name, bundleIdentifier: identifier, joules: watts * seconds, seconds: seconds, wakeups: Int(perSecond * seconds))
            }
            var log = HiddenDrainLog()
            for day in 0..<7 {
                let date = now.addingTimeInterval(-Double(day) * 24 * 3600)
                log.record(
                    [
                        helper("SyncAgent", .launchAgent, by: "Notes", "com.apple.Notes", joules: 1900, wakeups: 210_000),
                        helper("Updater", .launchAgent, by: "Safari", "com.apple.Safari", joules: 800, wakeups: 9_000),
                        helper("vmnetd", .launchDaemon, by: "Terminal", "com.apple.Terminal", joules: 420, wakeups: nil),
                        helper("Menu Helper", .appHelper, by: "Music", "com.apple.Music", joules: 260, wakeups: 31_000),
                        helper("local-server", .launchAgent, by: nil, nil, joules: 90, wakeups: 14_400),
                        app("Messages", "com.apple.MobileSMS", watts: 0.06, perSecond: 41), app("Safari", "com.apple.Safari", watts: 1.4, perSecond: 88),
                        app("Mail", "com.apple.mail", watts: 0.2, perSecond: 6.2), app("Notes", "com.apple.Notes", watts: 0.04, perSecond: 1.8),
                    ], at: date)
                log.record(
                    awake: [
                        .init(key: "com.apple.Music", name: "Music", seconds: 5400), .init(key: "com.apple.FaceTime", name: "FaceTime", seconds: 2700),
                        .init(key: "process:caffeinate", name: "caffeinate", seconds: 900),
                    ], at: date)
                log.record(RestUse(seconds: 4.2 * 3600, points: 48), in: .inUse, at: date)
                log.record(RestUse(seconds: 0.8 * 3600, points: 2.3), in: .displayOff, at: date)
                log.record(RestUse(seconds: 9 * 3600, points: 5.1), in: .lidClosed, at: date)
            }
            return log
        }

        /// A night's wakes: the network all along, upkeep now and then, a mouse once, and the lid in the morning.
        static func makeWakes(from start: Date, hours: Double, used: Int) -> WakeTimeline {
            func run(_ reason: WakeReason, _ from: Double, _ to: Double, count: Int, awake: TimeInterval, used: Int = 0) -> WakeTimeline.Run {
                WakeTimeline.Run(
                    reason: reason, start: start.addingTimeInterval(from * hours * 3600), end: start.addingTimeInterval(to * hours * 3600), count: count,
                    awake: awake, used: used)
            }
            return WakeTimeline(
                runs: [
                    run(.network, 0.02, 0.3, count: 64, awake: 64 * 6, used: used / 2), run(.scheduled, 0.12, 0.12, count: 1, awake: 45),
                    run(.bluetooth, 0.34, 0.36, count: 9, awake: 70, used: used / 6), run(.network, 0.5, 0.85, count: 38, awake: 38 * 6, used: used / 4),
                    run(.scheduled, 0.61, 0.62, count: 2, awake: 130),
                ], endedBy: .lid)
        }

        private struct SplitMix {
            var state: UInt64
            init(seed: UInt64) { state = seed }
            mutating func next() -> Double {
                state &+= 0x9E37_79B9_7F4A_7C15
                var z = state
                z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
            }
        }
    }
#endif
