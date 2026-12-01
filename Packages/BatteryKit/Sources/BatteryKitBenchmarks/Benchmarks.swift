import BatteryKit
import Foundation

/// Everything timed, with what the app can afford for each. Budgets follow
/// from how often the app does the work: something done every two seconds
/// while the panel is open has to be far cheaper than something done once
/// at launch. They're set well above what a Mac takes today, so only a real
/// regression (or a much slower Mac) trips them; the baseline catches
/// smaller slips on the Mac that recorded it.
enum Benchmarks {
    static let all: [Benchmark] = history + profile + store + measuring + panel

    // MARK: - History: recorded all day, read when the panel opens

    static let history: [Benchmark] = [
        // On every battery level change, with a full day already held. The clock barely moves from run to run, so
        // the day stays full instead of the runs pushing it out of the 24 hours kept.
        Benchmark("history.recordLevel", budget: .microseconds(100)) {
            let state = Box((history: Fixtures.fullDay(), date: Fixtures.now, percentage: 50))
            return {
                state.value.date += 0.001
                state.value.percentage = state.value.percentage == 50 ? 49 : 50
                state.value.history.record(Fixtures.snapshot(state.value.percentage, pluggedIn: false), at: state.value.date)
            }
        },
        // Every five minutes on battery.
        Benchmark("history.recordSample", budget: .milliseconds(1)) {
            let state = Box((history: Fixtures.fullDay(), date: Fixtures.now, index: 0))
            return {
                state.value.date += 300
                state.value.index += 1
                state.value.history.record(
                    joules: Fixtures.joules(for: state.value.index), seconds: 300, systemWatts: 9, at: state.value.date)
            }
        },
        // Each time the panel draws its chart.
        Benchmark("history.levelBuckets", budget: .microseconds(200)) {
            let history = Fixtures.fullDay()
            let current = Fixtures.snapshot(40, pluggedIn: false)
            return { blackHole(history.levelBuckets(endingAt: Fixtures.now, current: current)) }
        },
        Benchmark("history.appEnergy", budget: .microseconds(500)) {
            let history = Fixtures.fullDay()
            let start = Fixtures.now.addingTimeInterval(-BatteryHistory.retention)
            return { blackHole(history.appEnergy(since: start)) }
        },
        Benchmark("history.sampledTime", budget: .microseconds(100)) {
            let history = Fixtures.fullDay()
            let start = Fixtures.now.addingTimeInterval(-BatteryHistory.retention)
            return { blackHole(history.sampledTime(since: start)) }
        },
        Benchmark("history.sinceUnplugged", budget: .microseconds(50)) {
            let history = Fixtures.fullDay()
            let current = Fixtures.snapshot(40, pluggedIn: false)
            return { blackHole(history.sinceUnplugged(current, now: Fixtures.now)) }
        },
    ]

    // MARK: - Two weeks, and the insights: every five minutes on battery, and when the panel shows ten days

    static let profile: [Benchmark] = [
        Benchmark("profile.recordSample", budget: .microseconds(200)) {
            let state = Box((profile: Fixtures.twoWeeks(), index: 0))
            let history = Fixtures.fullDay()
            return {
                state.value.index += 1
                var sample = history.samples[state.value.index % history.samples.count]
                sample.date = Fixtures.now.addingTimeInterval(Double(state.value.index) * 0.001)
                state.value.profile.record(sample, apps: history.apps)
            }
        },
        Benchmark("profile.days", budget: .microseconds(200)) {
            let profile = Fixtures.twoWeeks()
            return { blackHole(profile.days(10, endingAt: Fixtures.now)) }
        },
        Benchmark("profile.appEnergy", budget: .milliseconds(1)) {
            let profile = Fixtures.twoWeeks()
            let start = Fixtures.now.addingTimeInterval(-10 * 24 * 3600)
            return { blackHole(profile.appEnergy(since: start)) }
        },
        // Settings' History pane, when it opens or the period changes: a year by the week, and one app over it.
        Benchmark("report.year", budget: .milliseconds(30)) {
            let profile = Fixtures.year()
            let start = Fixtures.now.addingTimeInterval(-365 * 24 * 3600)
            return { blackHole(profile.report(from: start, to: Fixtures.now, granularity: .week)) }
        },
        Benchmark("report.appYear", budget: .milliseconds(40)) {
            let profile = Fixtures.year()
            let start = Fixtures.now.addingTimeInterval(-365 * 24 * 3600)
            let key = profile.appEnergy(since: start).first?.id ?? ""
            return { blackHole(profile.appReport(for: key, from: start, to: Fixtures.now, granularity: .week)) }
        },
        Benchmark("insights.usualDrain", budget: .milliseconds(2)) {
            let history = Fixtures.fullDay()
            let profile = Fixtures.twoWeeks()
            return { blackHole(UsualDrainCheck.check(history: history, profile: profile, now: Fixtures.now)) }
        },
        Benchmark("insights.newApps", budget: .milliseconds(2)) {
            let history = Fixtures.fullDay()
            let profile = Fixtures.twoWeeks()
            return { blackHole(NewAppCheck.newApps(history: history, profile: profile, now: Fixtures.now)) }
        },
        // 0.6.0: worked out whenever the battery changes on battery (about once a minute), an app opens or quits, or
        // the history changes: the likely time left and its faster and slower ends, each followed out to empty.
        Benchmark("forecast.compute", budget: .milliseconds(1)) {
            let history = Fixtures.fullDay()
            let profile = Fixtures.twoWeeks()
            let snapshot = BatterySnapshot(percentage: 64, powerSource: .battery, chargeState: .discharging, timeRemaining: 4 * 3600)
            return { blackHole(ForecastModel.forecast(snapshot: snapshot, profile: profile, history: history, now: Fixtures.now)) }
        },
        // With an idle Mac, the slowest pace the forecast follows step by step, out to two days.
        Benchmark("forecast.idle", budget: .milliseconds(1)) {
            let history = Fixtures.fullDay()
            let profile = Fixtures.twoWeeks()
            let snapshot = BatterySnapshot(percentage: 100, powerSource: .battery, chargeState: .discharging, timeRemaining: 60 * 3600)
            let session = AppSession(app: Fixtures.apps[0], macWatts: 14, pointsPerHour: 20)
            return {
                blackHole(ForecastModel.forecast(snapshot: snapshot, profile: profile, history: history, now: Fixtures.now, session: session))
            }
        },
        // Whenever the history changes (every five minutes on battery): what each app draws while running.
        Benchmark("profile.appDraws", budget: .milliseconds(2)) {
            let profile = Fixtures.twoWeeks()
            let start = Fixtures.now.addingTimeInterval(-UsageProfile.retention)
            return { blackHole(profile.appDraws(since: start)) }
        },
        // With each estimate, from what's open: picking the app that sets the pace.
        Benchmark("session.choose", budget: .microseconds(100)) {
            let profile = Fixtures.twoWeeks()
            let start = Fixtures.now.addingTimeInterval(-UsageProfile.retention)
            let draws = profile.appDraws(since: start)
            let usual = profile.averageWatts(since: start)
            let open = Fixtures.apps.prefix(30).map(\.key)
            return {
                blackHole(AppSession.choose(open: open, draws: draws, apps: profile.apps, usualWatts: usual, pointsPerJoule: 100 / (60 * 3600.0)))
            }
        },
        // Whenever the panel's history, the widgets or an app's card show the last 24 hours: every app's battery,
        // Display & System and while asleep.
        Benchmark("profile.ledgerDay", budget: .microseconds(500)) {
            let profile = Fixtures.twoWeeks()
            let start = Fixtures.now.addingTimeInterval(-BatteryHistory.retention)
            return { blackHole(profile.ledger(from: start, to: Fixtures.now)) }
        },
        // Whenever the battery changes while charging: the time to the target, from this charge's percents.
        Benchmark("chargeTime.estimate", budget: .microseconds(200)) {
            var history = BatteryHistory()
            var date = Fixtures.now.addingTimeInterval(-3600)
            history.record(Fixtures.snapshot(30, pluggedIn: false), at: date)
            for level in 30...70 {
                date += 70
                history.record(
                    BatterySnapshot(percentage: level, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 3600), at: date)
            }
            let snapshot = BatterySnapshot(percentage: 70, powerSource: .powerAdapter, chargeState: .charging, timeRemaining: 3600)
            let charge = history
            let curve = ChargeCurve()
            let now = date.addingTimeInterval(30)
            return { blackHole(ChargeTimeModel.estimate(snapshot: snapshot, history: charge, curve: curve, now: now)) }
        },
        Benchmark("weeklySummary", budget: .milliseconds(5)) {
            let profile = Fixtures.twoWeeks()
            return { blackHole(profile.lastWeekSummary(now: Fixtures.now)) }
        },
    ]

    // MARK: - The store: written every five minutes on battery, opened once at launch, on the main thread

    static let store: [Benchmark] = [
        // A sample, its hour and its apps, written to a store that already holds a full day.
        Benchmark("store.recordSample", budget: .milliseconds(10), tolerance: 1) {
            let url = FileManager.default.temporaryDirectory.appending(path: "BatteryKitBenchmarks-\(UUID().uuidString)/History.store")
            let state = await MainActor.run { Box((store: Self.filledStore(at: url), date: Date(), index: 0)) }
            return {
                await MainActor.run {
                    state.value.date += 300
                    state.value.index += 1
                    state.value.store.record(joules: Fixtures.joules(for: state.value.index), seconds: 300, systemWatts: 9, at: state.value.date)
                    try? state.value.store.save()
                }
            }
        },
        // Opening a store with a full day and its summaries, and reading it all into memory.
        Benchmark("store.open", budget: .milliseconds(150), tolerance: 1) {
            let url = FileManager.default.temporaryDirectory.appending(path: "BatteryKitBenchmarks-\(UUID().uuidString)/History.store")
            await MainActor.run { _ = Self.filledStore(at: url) }
            return { await MainActor.run { blackHole(try? HistoryStore(url: url)) } }
        },
    ]

    /// A store on disk holding a day like ``Fixtures/fullDay(endingAt:)``, ending now so opening it trims nothing.
    @MainActor private static func filledStore(at url: URL) -> HistoryStore {
        let store = HistoryStore.open(at: url)
        store.importLegacy(Fixtures.fullDay(endingAt: Date()))
        try? store.save()
        return store
    }

    // MARK: - Measuring apps: every two seconds while the panel is open

    static let measuring: [Benchmark] = [
        // The real thing: every process on this Mac. Depends on how many are running, hence the wide tolerance.
        Benchmark("sampler.sampleEnergy", budget: .milliseconds(25), tolerance: 1.5) {
            let sampler = ProcessEnergySampler()
            _ = await sampler.sampleEnergy()
            return { blackHole(await sampler.sampleEnergy()) }
        },
        Benchmark("powerSource.read", budget: .milliseconds(2), tolerance: 1.5) {
            { blackHole(PowerSourceReader.read()) }
        },
        Benchmark("systemPower.currentWatts", budget: .milliseconds(5), tolerance: 1.5) {
            let reader = SystemPowerReader()
            return { blackHole(reader.currentWatts()) }
        },
        Benchmark("smoother.add", budget: .milliseconds(1)) {
            let state = Box((smoother: PowerSmoother<Int32>(), round: 0))
            let rounds = (0..<8).map { Fixtures.powerReadings(count: 400, round: $0) }
            return {
                state.value.round = (state.value.round + 1) % rounds.count
                state.value.smoother.add(rounds[state.value.round])
            }
        },
        // Every five minutes on battery.
        Benchmark("runaway.add", budget: .microseconds(100)) {
            let history = Fixtures.fullDay()
            let state = Box((detector: RunawayDetector(), index: 0))
            return {
                let samples = history.samples
                state.value.index = (state.value.index + 1) % samples.count
                var sample = samples[state.value.index]
                // Back to back, so the detector always has a continuous window to work with.
                sample.date = Fixtures.now.addingTimeInterval(Double(state.value.index) * 300)
                if state.value.index == 0 { state.value.detector.reset() }
                blackHole(state.value.detector.add(sample))
            }
        },
    ]

    // MARK: - The panel: on every redraw

    static let panel: [Benchmark] = [
        Benchmark("gauge.layout", budget: .microseconds(20)) {
            {
                blackHole(GaugeLayout(width: 288, level: 0.64, shares: [0.31, 0.18, 0.09, 0.04], labelWidth: 60))
            }
        },
        Benchmark("estimates.sliceShares", budget: .microseconds(20)) {
            let estimates = Estimates(snapshot: Fixtures.snapshot(64, pluggedIn: false), systemWatts: 14)
            return { blackHole(estimates.sliceShares(forAppsDrawing: [2.6, 1.4, 0.9, 0.3])) }
        },
        // Once per app that shows up, for its slice's colour.
        Benchmark("iconPalette.dominantColor", budget: .microseconds(500)) {
            let pixels = Fixtures.iconPixels()
            return { blackHole(IconPalette.dominantColor(rgba: pixels)) }
        },
        // Once per charging sweep, when the level changes.
        Benchmark("glint.frames", budget: .microseconds(50)) {
            { blackHole(ChargingGlint(bodyWidth: 23, level: 0.62)) }
        },
    ]
}
