import AppKit
import BatteryKit
import OSLog
import Observation

/// Keeps the ``HiddenDrainLog``, for Settings › Stats' Background and Sleep tabs.
///
/// Like ``LongevityRecorder``, it has no schedule of its own. ``HistoryRecorder`` hands it each energy sample (every five
/// minutes on battery) split by program, and calls ``look(_:)`` with every vitals reading to see what's keeping the Mac
/// awake, which macOS answers in well under a millisecond. The display, the lid and sleep are announced by macOS. It's
/// saved as JSON next to the history, at most every half hour and on quitting.
@Observable
final class HiddenDrainRecorder {
    private(set) var log: HiddenDrainLog
    /// Goes up whenever the log changes, for views that work something out from it once and keep it.
    private(set) var revision = 0

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private let url: URL?
    @ObservationIgnored private var lastSaved = Date.distantPast
    @ObservationIgnored private var tokens: [any NSObjectProtocol] = []

    @ObservationIgnored private var rest = RestTracker()
    @ObservationIgnored private var isDisplayOn = true
    @ObservationIgnored private var displayWake: Task<Void, Never>?

    @ObservationIgnored private var awake = AwakeTracker()
    @ObservationIgnored private var lastLook: SuspendingClock.Instant?

    @ObservationIgnored private var catalog: (value: HelperCatalog, loaded: Date)?
    /// What each process is, looked up once; `nil` for one that isn't followed.
    @ObservationIgnored private var known: [pid_t: HiddenDrainLog.Program?] = [:]

    private static let saveInterval: TimeInterval = 30 * 60
    /// Apps come and go, but rarely.
    private static let catalogLifetime: TimeInterval = 12 * 3600
    /// The battery's level takes a moment to catch up after waking: what it used asleep counts as that.
    private static let settleTime: Duration = .seconds(4)

    /// `url` `nil` keeps it in memory only.
    init(url: URL?) {
        self.url = url
        log = url.map(HiddenDrainLog.load(from:)) ?? HiddenDrainLog()
    }

    func start(model: AppModel) {
        self.model = model
        isDisplayOn = CGDisplayIsAsleep(CGMainDisplayID()) == 0
        let center = NSWorkspace.shared.notificationCenter
        func observe(_ name: Notification.Name, _ action: @escaping @MainActor (HiddenDrainRecorder) -> Void) {
            tokens.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { if let self { action(self) } }
                })
        }
        observe(NSWorkspace.screensDidSleepNotification) { $0.displayDidSleep() }
        observe(NSWorkspace.willSleepNotification) { $0.displayDidSleep() }
        observe(NSWorkspace.screensDidWakeNotification) { $0.displayDidWake() }
    }

    /// It's part of Sleep & Background, and works from the history's samples.
    private var isOn: Bool { model.map { $0.settings.recordsHistory && $0.settings.isOn(.sleep) } ?? false }

    /// The history, or Sleep & Background, was turned off: nothing is followed until it's back.
    func pause() {
        rest.reset()
        awake.reset()
        lastLook = nil
    }

    /// Forgets everything, on disk too.
    func clear() {
        log.removeAll()
        pause()
        changed()
        save()
    }

    /// Writes what hasn't been saved yet, before the app quits.
    func flush() {
        save()
    }

    // MARK: - Programs

    /// An energy sample: what each app and program used over `seconds`, and how often it woke the processor.
    func record(_ owners: [OwnerUse], seconds: Double) {
        guard seconds > 0, isOn else { return }
        Task {
            let catalog = await currentCatalog()
            var programs: [HiddenDrainLog.Program] = []
            for owner in owners {
                guard var program = program(owner.pid, catalog: catalog) else { continue }
                program.joules = owner.joules
                program.seconds = seconds
                program.wakeups = owner.wakeups
                programs.append(program)
            }
            let running = Set(owners.map(\.pid))
            known = known.filter { running.contains($0.key) }
            log.record(programs)
            changed()
            saveIfDue()
        }
    }

    private func currentCatalog() async -> HelperCatalog {
        if let catalog, Date().timeIntervalSince(catalog.loaded) < Self.catalogLifetime { return catalog.value }
        let value = await Task.detached(priority: .utility) { HelperCatalog.load() }.value
        catalog = (value, Date())
        return value
    }

    private func program(_ pid: pid_t, catalog: HelperCatalog) -> HiddenDrainLog.Program? {
        if let program = known[pid] { return program }
        let program = Self.lookUp(pid, catalog: catalog)
        known[pid] = .some(program)
        return program
    }

    /// An app you see, a command you ran, or a helper: something that runs by itself without being either. macOS's own
    /// processes are left out, as there's nothing to do about them, and so is this app.
    private static func lookUp(_ pid: pid_t, catalog: HelperCatalog) -> HiddenDrainLog.Program? {
        guard pid != ProcessInfo.processInfo.processIdentifier, let path = ProcessName.path(of: pid),
            !path.hasPrefix(Bundle.main.bundlePath + "/")
        else { return nil }
        let arguments = CommandName.arguments(of: pid) ?? []
        if let app = NSRunningApplication(processIdentifier: pid), let bundle = app.bundleURL?.path(percentEncoded: false) {
            let isOwnApp = HelperCatalog.enclosingApp(of: path) == (bundle.hasSuffix("/") ? String(bundle.dropLast()) : bundle)
            // A menu bar app is one you see, unless it lives inside another app or a launch agent runs it.
            let isSeen =
                app.activationPolicy == .regular
                || app.activationPolicy == .accessory && isOwnApp && !InstalledApp.isPartOfMacOS(path)
                    && catalog.job(running: path, arguments: arguments) == nil
            if isSeen, let name = app.localizedName { return .init(name: name, bundleIdentifier: app.bundleIdentifier) }
        }
        if Ownership.isCommand(pid) || Ownership.isStartedByAnother(pid) {
            return CommandName.of(pid).map { .init(name: $0) }
        }
        guard !InstalledApp.isPartOfMacOS(path), !["/private/var/", "/Library/Developer/"].contains(where: path.hasPrefix) else { return nil }
        return .init(name: CommandName.of(pid) ?? ProcessName.of(pid), path: path, origin: catalog.origin(ofProgramAt: path, arguments: arguments))
    }

    // MARK: - Awake

    /// A look at what's keeping the Mac awake, and at the level, every few minutes.
    func look(_ snapshot: BatterySnapshot) {
        guard isOn else { return }
        note(snapshot)
        let now = SuspendingClock.now
        // Time asleep doesn't count: the lid closed puts the Mac to sleep whatever an app asked for.
        let elapsed = lastLook.map { Double((now - $0).components.seconds) } ?? 0
        lastLook = now
        let holders = SleepMonitor.currentHolders().filter { $0.id != Bundle.main.bundleIdentifier }
        let added = awake.note(holders.map { .init(key: $0.id, name: $0.name, since: $0.since) }, awake: elapsed, at: Date())
        if !added.isEmpty {
            log.record(awake: holders.compactMap { holder in added[holder.id].map { .init(key: holder.id, name: holder.name, seconds: $0) } })
            changed()
        }
        if !snapshot.isPluggedIn { reportKeptAwake() }
        saveIfDue()
    }

    private func reportKeptAwake() {
        guard let model, model.settings.notifiesWhenKeptAwake else { return }
        for (key, hold) in awake.overdue(after: Double(model.settings.keptAwakeHours) * 3600) {
            // The app you're using is meant to keep the Mac awake. It's looked at again once you've moved on.
            if isDisplayOn, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == key { continue }
            awake.markReported(key)
            Task { await model.notifier.notifyKeptAwake(by: hold.name, bundleIdentifier: key, seconds: hold.seconds) }
        }
    }

    // MARK: - At rest

    func powerChanged(_ snapshot: BatterySnapshot) {
        note(snapshot)
    }

    private func displayDidSleep() {
        displayWake?.cancel()
        displayWake = nil
        // What it used until now was in use; from here on, it isn't.
        isDisplayOn = false
        noteNow()
    }

    private func displayDidWake() {
        displayWake?.cancel()
        displayWake = Task { [weak self] in
            try? await Task.sleep(for: Self.settleTime)
            guard !Task.isCancelled, let self else { return }
            isDisplayOn = true
            noteNow()
        }
    }

    private func noteNow() {
        guard isOn, let model else { return }
        note(model.battery.snapshot)
    }

    private func note(_ snapshot: BatterySnapshot) {
        guard snapshot.hasBattery, !LaunchOptions.pretendsBattery, !LaunchOptions.pretendsHistory else { return }
        let state = RestState(isDisplayOn: isDisplayOn, isLidClosed: RestReader.isLidClosed())
        let level = RestReader.level() ?? Double(snapshot.percentage)
        guard let stretch = rest.note(state, level: level, isPluggedIn: snapshot.isPluggedIn, at: Date()) else { return }
        log.record(stretch.use, in: stretch.state)
        changed()
    }

    // MARK: - Saving

    private func changed() {
        revision += 1
    }

    private func saveIfDue() {
        if Date().timeIntervalSince(lastSaved) >= Self.saveInterval { save() }
    }

    private func save() {
        guard let url else { return }
        lastSaved = Date()
        do {
            try log.save(to: url)
        } catch {
            Logger.app.error("Couldn't save the hidden drain log: \(error.localizedDescription, privacy: .public)")
        }
    }

    #if DEBUG
        /// Shows a made-up log, for previews.
        func preview(_ log: HiddenDrainLog) {
            self.log = log
            revision += 1
        }
    #endif
}
