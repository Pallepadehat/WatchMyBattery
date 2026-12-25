import AppKit
import BatteryKit
import OSLog
import Observation

/// Keeps the battery's history: the last 24 hours of its level and the apps
/// using it, for the panel's chart and the runaway app notification, and
/// hourly summaries (two weeks of them unless Settings keeps more), for the
/// ten-day chart, the insights and exporting.
///
/// The level comes free with every power source notification. Apps are
/// measured only on battery, and rarely: every five minutes, with a minute's
/// leeway so macOS can fold the wake-up into others. The kernel keeps
/// counting each process's energy in between, so a rare sample still sees
/// everything an app used, except apps that opened and quit between two
/// samples. A sample is a few hundred cheap system calls.
///
/// It's all kept with SwiftData (``HistoryStore``), which writes only what
/// changed: a row for each level change or sample, and the hour it touched.
///
/// The battery's vitals (``BatteryVitals``: its temperature, voltage, charging,
/// what the Mac drew and the charger gave, and its health) are read every five
/// minutes, plugged in or not, with the same leeway, into a store of their own
/// (``VitalsStore``). A reading is a few registry reads; health, which takes
/// `system_profiler`, is read once a day.
@Observable
final class HistoryRecorder {
    private(set) var history: BatteryHistory
    private(set) var profile: UsageProfile {
        didSet { updateDerived() }
    }
    /// How much of the battery a joule is on this Mac (``UsageProfile/pointsPerJoule``), kept with the profile so
    /// every app row doesn't work it out again: "Safari used 6% of the battery".
    private(set) var pointsPerJoule: Double?
    /// What each app draws while running, and the Mac with it (``UsageProfile/appDraws(since:calendar:)``), over the
    /// last two weeks: for the time left with an app open. Kept with the profile, as it's read on every estimate.
    @ObservationIgnored private(set) var appDraws: [String: AppDraw] = [:]
    /// The Mac's average draw on battery over the same two weeks.
    @ObservationIgnored private(set) var usualWatts: Double?
    /// How this battery's charging slows down as it fills, learned from its charges (``ChargeCurve``).
    @ObservationIgnored private(set) var chargeCurve = ChargeCurve()
    /// Goes up whenever the profile changes, for views that work something out from it once and keep it (Settings ›
    /// History), rather than comparing whole profiles.
    private(set) var revision = 0
    private(set) var vitals: BatteryVitals
    /// Goes up whenever the vitals change, like ``revision``.
    private(set) var vitalsRevision = 0
    /// The battery's capacity, cells and resistance day by day, and its discharges, for the longevity pages.
    let longevity: LongevityRecorder

    /// What uses the battery unseen: helpers, wakeups, what keeps the Mac awake, and the drain at rest.
    let hiddenDrain: HiddenDrainRecorder

    /// Called after every energy sample, for the insights to take another look.
    @ObservationIgnored var didRecordSample: () -> Void = {}

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private let store: HistoryStore
    @ObservationIgnored private let vitalsStore: VitalsStore
    @ObservationIgnored private let readingsReader = BatteryReadingsReader()
    @ObservationIgnored private var vitalsTask: Task<Void, Never>?
    @ObservationIgnored private var isReadingHealth = false
    @ObservationIgnored private let sampler = ProcessEnergySampler()
    @ObservationIgnored private let systemPower = SystemPowerReader()
    @ObservationIgnored private var appInfo = AppInfoCache()
    @ObservationIgnored private var detector = RunawayDetector()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var lastSaved = Date.distantPast
    /// Whether the last vitals reading found the battery holding, to notice when it reaches its limit.
    @ObservationIgnored private var wasHolding: Bool?
    /// Whether the battery was charging at the last reading, to learn from a charge once it's over.
    @ObservationIgnored private var wasCharging = false
    @ObservationIgnored private let chargeCurveURL: URL?

    static let interval: Duration = .seconds(5 * 60)
    private static let leeway: Duration = .seconds(60)
    private static let firstVitalsDelay: Duration = .seconds(120)
    /// The cell balance notification comes at most this often.
    private static let cellBalanceRepeat: TimeInterval = 30 * 24 * 3600
    /// Level changes are saved at most this often; samples are saved as they come.
    private static let saveInterval: TimeInterval = 5 * 60

    init(
        storeURL: URL? = HistoryRecorder.defaultStoreURL, legacyFileURL: URL? = HistoryRecorder.legacyFileURL,
        retention: TimeInterval = UsageProfile.retention
    ) {
        // A made-up battery (or history) shouldn't end up in the real history.
        let storeURL = LaunchOptions.pretendsBattery || LaunchOptions.pretendsHistory ? nil : storeURL
        store = HistoryStore.open(at: storeURL, retention: retention) { error in
            Logger.app.error("Couldn't open the battery history, starting it over: \(error.localizedDescription, privacy: .public)")
        }
        if store.isOnDisk, let legacyFileURL { Self.importLegacy(from: legacyFileURL, into: store) }
        history = store.history
        profile = store.profile
        chargeCurveURL = storeURL == nil ? nil : Self.chargeCurveURL
        if let chargeCurveURL { chargeCurve = ChargeCurve.load(from: chargeCurveURL) }
        let vitalsURL = storeURL == nil ? nil : Self.vitalsStoreURL
        vitalsStore = VitalsStore.open(at: vitalsURL, retention: retention) { error in
            Logger.app.error("Couldn't open the battery vitals, starting them over: \(error.localizedDescription, privacy: .public)")
        }
        vitals = vitalsStore.vitals
        longevity = LongevityRecorder(url: storeURL == nil ? nil : Self.longevityURL, levels: store.history.levels)
        hiddenDrain = HiddenDrainRecorder(url: storeURL == nil ? nil : Self.hiddenDrainURL)
        #if DEBUG
            if LaunchOptions.pretendsHistory {
                (history, profile) = PretendHistory.make()
                vitals = PretendHistory.makeVitals()
                chargeCurve = PretendHistory.makeChargeCurve()
                longevity.preview(PretendHistory.makeLongevity())
                hiddenDrain.preview(PretendHistory.makeHiddenDrain())
            }
        #endif
        updateDerived()
    }

    /// What's worked out from the profile once per change rather than once per use.
    private func updateDerived() {
        pointsPerJoule = profile.pointsPerJoule
        let since = Date().addingTimeInterval(-UsageProfile.retention)
        appDraws = profile.appDraws(since: since)
        usualWatts = profile.averageWatts(since: since)
    }

    /// `~/Library/Application Support/WatchMyBattery/History.store`, or in the folder of an isolated run.
    nonisolated static var defaultStoreURL: URL? { LaunchOptions.supportFolder?.appending(path: "History.store") }

    /// `Vitals.store`, next to the history.
    nonisolated static var vitalsStoreURL: URL? { LaunchOptions.supportFolder?.appending(path: "Vitals.store") }

    /// `ChargeCurve.json`, next to the history.
    nonisolated static var chargeCurveURL: URL? { LaunchOptions.supportFolder?.appending(path: "ChargeCurve.json") }

    /// `Longevity.json`, next to the history.
    nonisolated static var longevityURL: URL? { LaunchOptions.supportFolder?.appending(path: "Longevity.json") }

    /// `HiddenDrain.json`, next to the history.
    nonisolated static var hiddenDrainURL: URL? { LaunchOptions.supportFolder?.appending(path: "HiddenDrain.json") }

    /// Where the history was kept before 0.2.5, as a property list.
    nonisolated static var legacyFileURL: URL? { LaunchOptions.supportFolder?.appending(path: "History.plist") }

    /// Brings the old property list into the store, once, then removes it. Only into a store on disk, and only once
    /// it's safely there: if the store already has a history (after going back to an older version and forward again,
    /// say), the file is left alone rather than lost.
    private static func importLegacy(from url: URL, into store: HistoryStore) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let legacy = BatteryHistory.load(from: url)
        guard store.importLegacy(legacy) || legacy.isEmpty else {
            Logger.app.notice("Kept the old battery history file, as the store already has a history")
            return
        }
        do {
            try store.save()
            try FileManager.default.removeItem(at: url)
            Logger.app.notice("Moved the battery history into its new store")
        } catch {
            Logger.app.error("Couldn't move the battery history: \(error.localizedDescription, privacy: .public)")
        }
    }

    func start(model: AppModel) {
        self.model = model
        // A made-up history stays as it was made.
        guard !LaunchOptions.pretendsHistory else { return }
        longevity.cellsDriftedApart = { [weak model] gap in
            guard let model, model.settings.isOn(.health), model.settings.notifiesAboutCellBalance else { return }
            // A gap that stays is worth knowing about once in a while, not every day.
            if let last = model.settings.cellBalanceNotifiedAt, Date().timeIntervalSince(last) < Self.cellBalanceRepeat { return }
            model.settings.cellBalanceNotifiedAt = Date()
            Task { await model.notifier.notifyCellBalance(gap: gap) }
        }
        hiddenDrain.start(model: model)
        observe()
    }

    /// Writes what hasn't been saved yet, before the app quits.
    func flush() {
        save(force: true)
        saveVitals()
        longevity.flush()
        hiddenDrain.flush()
    }

    /// Forgets the whole history, on disk too.
    func clear() {
        store.removeAll()
        vitalsStore.removeAll()
        longevity.clear()
        hiddenDrain.clear()
        chargeCurve = ChargeCurve()
        saveChargeCurve()
        detector.reset()
        // Start again from the current level.
        if let model { store.record(model.battery.snapshot) }
        publish()
        save(force: true)
    }

    /// Keeps the hourly history this long from now on (Settings › Panel). A shorter time lets the older hours go.
    func setRetention(_ retention: TimeInterval) {
        store.setRetention(retention)
        vitalsStore.setRetention(retention)
        publish()
        save(force: true)
    }

    /// The history as a file, for a spreadsheet or a script.
    func export(_ format: HistoryExport.Format, sleeps: SleepLog) throws -> Data {
        try HistoryExport.data(format, history: history, profile: profile, sleeps: sleeps, vitals: vitals)
    }

    /// The "new app" notification went out for an app, so it isn't sent again.
    func markNotifiedAsNew(_ key: String) {
        store.markNotifiedAsNew(key)
        publish()
        save(force: true)
    }

    /// Its line in the panel was dismissed, for good.
    func markDismissedAsNew(_ key: String) {
        store.markDismissedAsNew(key)
        publish()
        save(force: true)
    }

    /// Hands the store's latest to observers, only where it changed, so the panel redraws only then.
    private func publish() {
        guard !LaunchOptions.pretendsHistory else { return }
        if history != store.history { history = store.history }
        if vitals != vitalsStore.vitals {
            vitals = vitalsStore.vitals
            vitalsRevision += 1
        }
        if profile != store.profile {
            profile = store.profile
            revision += 1
        }
    }

    // MARK: - Watching the battery

    /// Takes a new level down right away, ahead of ``observe()``, which does the rest (the same level twice counts once).
    func record(_ snapshot: BatterySnapshot) {
        guard let model, model.settings.recordsHistory, !LaunchOptions.pretendsHistory else { return }
        store.record(snapshot)
        publish()
    }

    private func observe() {
        guard let model else { return }
        let (snapshot, features) = withObservationTracking {
            (model.battery.snapshot, model.settings.features)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        guard features.isOn(.history) else {
            stopSampling(takingFinalSample: false)
            stopReadingVitals()
            hiddenDrain.pause()
            return
        }
        // Only for what's made from them: Stats' Charging, Health, Sleep and Background.
        let needsVitals = [AppFeature.charging, .health, .sleep].contains(where: features.isOn)
        if snapshot.hasBattery, needsVitals { startReadingVitals() } else { stopReadingVitals() }
        store.record(snapshot)
        longevity.track(snapshot)
        if features.isOn(.sleep) { hiddenDrain.powerChanged(snapshot) } else { hiddenDrain.pause() }
        publish()
        // A charge just ended (it's full, held at its limit, or unplugged): learn how it slowed down as it filled.
        if wasCharging, !snapshot.isCharging { learnFromCharge() }
        wasCharging = snapshot.isCharging
        save(force: false)
        if snapshot.hasBattery, !snapshot.isPluggedIn {
            startSampling()
        } else {
            stopSampling(takingFinalSample: true)
        }
    }

    private func startSampling() {
        guard task == nil else { return }
        task = Task { [weak self, sampler] in
            _ = await sampler.sampleEnergy()  // the baseline
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.interval, tolerance: Self.leeway)
                guard !Task.isCancelled else { break }
                let (joules, seconds) = await sampler.sampleEnergy()
                let owners = await sampler.owners()
                self?.record(joules, seconds: seconds)
                self?.hiddenDrain.record(owners, seconds: seconds)
            }
        }
    }

    /// Plugged in: what apps used since the last sample was still battery, so it's counted too.
    private func stopSampling(takingFinalSample: Bool) {
        guard let task else { return }
        task.cancel()
        self.task = nil
        detector.reset()
        Task { [weak self, sampler] in
            let (joules, seconds) = await sampler.sampleEnergy()
            let owners = await sampler.owners()
            await sampler.reset()
            guard takingFinalSample, seconds >= 30 else { return }
            self?.record(joules, seconds: seconds, checksRunaways: false)
            self?.hiddenDrain.record(owners, seconds: seconds)
        }
    }

    private func record(_ joules: [pid_t: Double], seconds: Double, checksRunaways: Bool = true) {
        guard seconds > 0 else { return }
        // Group by app, as several processes can share a bundle (two copies of an app, say).
        var byApp: [BatteryHistory.AppIdentity: Double] = [:]
        var pids: [String: pid_t] = [:]
        for (pid, value) in joules {
            guard let info = appInfo.info(for: pid) else { continue }
            let app = BatteryHistory.AppIdentity(name: info.name, bundleIdentifier: info.bundleIdentifier)
            byApp[app, default: 0] += value
            pids[app.key] = pid
        }
        appInfo.forget(except: Set(joules.keys))
        let systemWatts = systemPower.currentWatts()
        store.record(joules: byApp, seconds: seconds, systemWatts: systemWatts)
        publish()
        save(force: true)
        didRecordSample()

        guard checksRunaways, let sample = history.samples.last else { return }
        for key in detector.add(sample) {
            guard let app = history.apps[key], let pid = pids[key] else { continue }
            reportRunaway(app, pid: pid, systemWatts: systemWatts)
        }
    }

    private func reportRunaway(_ app: BatteryHistory.AppIdentity, pid: pid_t, systemWatts: Double?) {
        guard let model, model.settings.notifiesAboutRunawayApps,
            !model.settings.isExcluded(bundleIdentifier: app.bundleIdentifier),
            let running = NSRunningApplication(processIdentifier: pid), !running.isTerminated
        else { return }
        // The app you're using isn't running away: you're asking it to work. Try again once you've moved on.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
            detector.forget(app.key)
            return
        }
        let watts = detector.averageWatts(of: app.key) ?? 0
        let gained = Estimates(snapshot: model.battery.snapshot, systemWatts: systemWatts).timeGained(byQuitting: watts)
        Task { await model.notifier.notifyRunaway(app, pid: pid, minutes: Int(detector.window / 60), timeGained: gained) }
    }

    // MARK: - Charging

    private func learnFromCharge() {
        guard !LaunchOptions.pretendsHistory else { return }
        let before = chargeCurve
        chargeCurve.learn(from: history.levels)
        if chargeCurve != before { saveChargeCurve() }
    }

    private func saveChargeCurve() {
        guard let chargeCurveURL else { return }
        do {
            try chargeCurve.save(to: chargeCurveURL)
        } catch {
            Logger.app.error("Couldn't save the charge curve: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Vitals

    private func startReadingVitals() {
        guard vitalsTask == nil else { return }
        vitalsTask = Task { [weak self] in
            // Not right at launch, when everything else starts too (and the day's health read runs a process): a
            // couple of minutes later, then every five.
            try? await Task.sleep(for: Self.firstVitalsDelay, tolerance: Self.leeway)
            while !Task.isCancelled {
                self?.readVitals()
                try? await Task.sleep(for: Self.interval, tolerance: Self.leeway)
            }
        }
    }

    private func stopReadingVitals() {
        vitalsTask?.cancel()
        vitalsTask = nil
    }

    private func readVitals() {
        guard let model, !LaunchOptions.pretendsHistory else { return }
        let snapshot = model.battery.snapshot
        guard snapshot.hasBattery else { return }
        // Plugged in and not charging: held at the charge limit (or by Optimized Charging), or full.
        let isHolding = snapshot.isPluggedIn && (snapshot.chargeState == .charged || snapshot.chargeState == .notCharging)
        let readings = readingsReader.read()
        let reading = VitalsReading(
            readings: readings, flow: systemPower.currentFlow(), percentage: snapshot.percentage, isPluggedIn: snapshot.isPluggedIn,
            isHolding: isHolding, reachedLimit: isHolding && wasHolding == false)
        wasHolding = isHolding
        vitalsStore.record(reading)
        longevity.record(readings, snapshot: snapshot)
        hiddenDrain.look(snapshot)
        publish()
        saveVitals()
        readHealthIfNeeded()
    }

    /// Once a day: the maximum capacity and cycle count barely move from one day to the next.
    private func readHealthIfNeeded() {
        guard !isReadingHealth, vitals.healthDay(at: Calendar.current.startOfDay(for: Date())) == nil else { return }
        isReadingHealth = true
        Task { [weak self] in
            let health = await BatteryHealthReader.read()
            guard let self else { return }
            isReadingHealth = false
            guard let health else { return }
            vitalsStore.record(health: health)
            publish()
            saveVitals()
        }
    }

    private func saveVitals() {
        do {
            try vitalsStore.save()
        } catch {
            Logger.app.error("Couldn't save the battery vitals: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Saving

    /// Only what changed goes to disk, a few rows at a time, so it's done right here.
    private func save(force: Bool) {
        guard store.hasUnsavedChanges, force || Date().timeIntervalSince(lastSaved) >= Self.saveInterval else { return }
        lastSaved = Date()
        do {
            try store.save()
        } catch {
            Logger.app.error("Couldn't save the battery history: \(error.localizedDescription, privacy: .public)")
        }
    }

    #if DEBUG
        /// Shows a made-up history, for previews.
        func preview(vitals: BatteryVitals) {
            self.vitals = vitals
            vitalsRevision += 1
        }

        func preview(chargeCurve: ChargeCurve) {
            self.chargeCurve = chargeCurve
        }

        func preview(_ history: BatteryHistory, profile: UsageProfile = UsageProfile()) {
            self.history = history
            self.profile = profile
            revision += 1
        }
    #endif
}
