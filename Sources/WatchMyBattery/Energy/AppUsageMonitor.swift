import AppKit
import BatteryKit
import OSLog
import Observation
import SwiftUI

/// Finds the apps using the most energy, while someone's looking.
///
/// Sampling runs only between ``start()`` and ``stop()`` (while the panel is
/// open), so the app costs next to nothing the rest of the time.
@Observable
final class AppUsageMonitor {
    /// The hungriest apps, hungriest first.
    private(set) var apps: [AppUsage] = []
    /// The whole Mac's power draw, smoothed. `nil` until the first reading.
    private(set) var systemWatts: Double?
    /// What the Mac is getting from the charger right now, smoothed: zero on battery, `nil` until the first reading or
    /// on a Mac that doesn't say. Not the charger's rating: a 100 W charger gives a Mac drawing 7 W about 7 W.
    private(set) var chargerWatts: Double?
    /// `true` from ``start()`` until the first measurement arrives.
    private(set) var isWarmingUp = false
    /// The power no app accounts for: the display, graphics, Wi‑Fi and Bluetooth, and macOS's own processes. The
    /// Mac's whole draw, less what every app you could quit uses. `nil` until there's a reading of both.
    private(set) var systemSliceWatts: Double?

    /// The app whose processes the panel lists (its slice was clicked); `nil` for none. It stays until it's closed or
    /// the app quits, even once others overtake it and its slice is gone: you asked to look at it.
    var inspected: AppUsage? {
        didSet {
            guard inspected?.id != oldValue?.id else { return }
            if inspected != nil { isInspectingSystem = false }
            if inspected?.name != oldValue?.name || inspected?.kind != oldValue?.kind { inspectedProcesses = [] }
            refreshInspected()
        }
    }
    /// Display & System's card is open.
    var isInspectingSystem = false {
        didSet {
            guard isInspectingSystem != oldValue else { return }
            if isInspectingSystem {
                inspected = nil
                if let systemSliceWatts { refreshSystemBreakdown(slice: systemSliceWatts) }
            } else {
                systemBreakdown = nil
            }
        }
    }
    /// What Display & System is made of, while its card is open.
    private(set) var systemBreakdown: SystemBreakdown?
    /// Every process with a slice of its own (or one that's hidden), for telling what's left for Display & System.
    @ObservationIgnored private var sliceOwners: Set<pid_t> = []

    /// ``inspected``'s process ID.
    var inspectedApp: pid_t? { inspected?.id }
    /// ``inspectedApp`` and the helpers it started, hungriest first, from the latest sample.
    private(set) var inspectedProcesses: [ProcessEnergy] = []

    /// An app that was asked to quit and is still open a moment later, most
    /// likely asking about unsaved changes.
    private(set) var refusal: QuitRefusal?

    /// How many apps to list.
    var maximumApps = 4
    /// Bundle identifiers of apps that never get a slice.
    var excludedApps: Set<String> = [] {
        didSet {
            guard excludedApps != oldValue else { return }
            apps.removeAll { $0.bundleIdentifier.map(excludedApps.contains) ?? false }
        }
    }

    @ObservationIgnored private let sampler = ProcessEnergySampler()
    @ObservationIgnored private let systemPower = SystemPowerReader()
    @ObservationIgnored private var appPower = PowerSmoother<pid_t>()
    @ObservationIgnored private var systemPowerSmoother = SingleValueSmoother()
    @ObservationIgnored private var chargerPowerSmoother = SingleValueSmoother()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var appInfo = AppInfoCache()
    /// Apps we've asked to quit, hidden until they're gone (or give up quitting).
    @ObservationIgnored private var quitting: [pid_t: ContinuousClock.Instant] = [:]

    /// An app only gets a slice when it draws at least this much: less is a rounding error next to the display, and a
    /// slice reading "<0.1 W" or "costs less than a minute" tells you nothing you could act on.
    private static let minimumWatts = 0.1
    private static let interval: Duration = .seconds(2)
    /// The first reading comes quickly, so the panel fills in right away.
    private static let firstInterval: Duration = .milliseconds(500)
    /// How long an app gets to quit before we say it didn't.
    private static let quitGracePeriod: Duration = .seconds(1.5)

    // MARK: - Sampling

    func start() {
        guard task == nil else { return }
        isWarmingUp = apps.isEmpty
        task = Task { [weak self, sampler] in
            _ = await sampler.sample()  // the baseline
            var interval = Self.firstInterval
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { break }
                let readings = await sampler.sample()
                self?.update(with: readings)
                interval = Self.interval
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        inspected = nil
        isInspectingSystem = false
        chargerPowerSmoother.reset()
        chargerWatts = nil
        Task { [sampler] in await sampler.reset() }
    }

    // MARK: - Quitting

    /// Asks the app to quit, the same as choosing Quit from its menu. Apps with
    /// unsaved work can still ask what to do with it.
    ///
    /// If it's still running a moment later, its slice comes straight back and
    /// ``refusal`` says so, instead of the slice quietly reappearing later.
    func quit(_ app: AppUsage) {
        guard app.canQuit, let running = RunningProgram(pid: app.id, isApp: app.isApp) else { return }
        if refusal?.id == app.id { refusal = nil }
        quitting[app.id] = .now
        apps.removeAll { $0.id == app.id }
        guard running.terminate() else {
            Logger.app.notice("\(app.name, privacy: .public) refused to quit")
            refuse(app, running: running)
            return
        }
        Task { [weak self] in
            try? await Task.sleep(for: Self.quitGracePeriod)
            guard !running.isTerminated, self?.quitting[app.id] != nil else { return }
            self?.refuse(app, running: running)
        }
    }

    /// Quits an app straight away, without letting it ask about unsaved changes: for an app that's stopped
    /// responding, or one that wouldn't quit. Unsaved work is lost.
    func forceQuit(_ pid: pid_t) {
        let known = (apps + [inspected].compactMap { $0 }).first { $0.id == pid }
        let isApp = known?.isApp ?? (refusal?.id == pid ? refusal?.isApp : nil) ?? true
        guard let running = RunningProgram(pid: pid, isApp: isApp) else { return }
        if refusal?.id == pid { refusal = nil }
        if inspected?.id == pid { inspected = nil }
        quitting[pid] = .now
        apps.removeAll { $0.id == pid }
        if !running.forceTerminate() {
            Logger.app.error("Couldn't force process \(pid, privacy: .public) to quit")
        }
    }

    /// Brings an app that wouldn't quit to the front, where its question is waiting.
    func showRefusedApp() {
        guard let refusal else { return }
        NSRunningApplication(processIdentifier: refusal.id)?.activate()
        self.refusal = nil
    }

    func dismissRefusal() {
        refusal = nil
    }

    private func refuse(_ app: AppUsage, running: RunningProgram) {
        quitting[app.id] = nil
        refusal = QuitRefusal(id: app.id, name: app.name, icon: app.icon, isApp: app.isApp)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        // Put the slice back right away, without waiting for the next reading.
        if !apps.contains(where: { $0.id == app.id }), apps.count < maximumApps {
            apps.append(app)
            apps.sort { $0.watts > $1.watts }
        }
        // Forget it once the app goes after all (the user saved or discarded their changes).
        let pid = app.id
        Task { [weak self] in
            for _ in 0..<120 {
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(500))
                guard self?.refusal?.id == pid else { return }
                if running.isTerminated {
                    self?.refusal = nil
                    self?.apps.removeAll { $0.id == pid }
                    return
                }
            }
            if self?.refusal?.id == pid { self?.refusal = nil }
        }
    }

    // MARK: - Hungriest app

    /// Measures for a moment and returns the app using the most energy, for
    /// the low battery notification. Works while the panel is closed, too.
    func hungriestApp() async -> AppUsage? {
        let sampler = ProcessEnergySampler()
        _ = await sampler.sample()
        try? await Task.sleep(for: .seconds(2))
        let readings = await sampler.sample()
        var cache = AppInfoCache()
        for (pid, watts) in readings.sorted(by: { $0.value > $1.value }) where watts >= Self.minimumWatts {
            guard let info = cache.info(for: pid), !(info.bundleIdentifier.map(excludedApps.contains) ?? false) else { continue }
            guard info.kind != .macOS else { continue }
            return AppUsage(
                id: pid, name: info.name, bundleIdentifier: info.bundleIdentifier, icon: info.icon, tint: info.tint, watts: watts,
                kind: info.kind, isCommand: info.isCommand)
        }
        return nil
    }

    // MARK: - Previews

    #if DEBUG
        /// Shows made-up apps, for previews.
        func preview(apps: [AppUsage], systemWatts: Double, chargerWatts: Double? = nil, refusal: QuitRefusal? = nil) {
            self.apps = apps
            self.systemWatts = systemWatts
            self.chargerWatts = chargerWatts
            self.refusal = refusal
            systemSliceWatts = max(systemWatts - apps.reduce(0) { $0 + $1.watts } - 1.2, 0)
        }

        /// Shows Display & System's card, for previews.
        func preview(system breakdown: SystemBreakdown) {
            isInspectingSystem = true
            systemBreakdown = breakdown
        }

        /// Shows made-up processes for the inspected app, for previews.
        func preview(inspecting pid: pid_t, processes: [ProcessEnergy]) {
            inspected = apps.first { $0.id == pid }
            inspectedProcesses = processes
        }
    #endif

    // MARK: - Each sample

    private func update(with readings: [pid_t: Double]) {
        appPower.add(readings)
        let flow = systemPower.currentFlow()
        if let flow { systemPowerSmoother.add(flow.systemWatts) }
        if let charger = flow?.chargerWatts {
            // Nothing coming in (on battery, or the charger's held back) is taken as it is, and so is the first watt after
            // it: easing from zero would read, for a few seconds after plugging in, as the battery making up for the charger.
            if charger == 0 || chargerPowerSmoother.value == 0 { chargerPowerSmoother.reset() }
            chargerPowerSmoother.add(charger)
        } else {
            chargerPowerSmoother.reset()
        }
        // Every change redraws the panel, so only ones that would show are published (see `DisplayThreshold`).
        if DisplayThreshold.watts.isVisible(from: systemWatts, to: systemPowerSmoother.value) {
            systemWatts = systemPowerSmoother.value
        }
        if DisplayThreshold.watts.isVisible(from: chargerWatts, to: chargerPowerSmoother.value) {
            chargerWatts = chargerPowerSmoother.value
        }

        // Give apps that were asked to quit a few seconds before they may show up again.
        let now = ContinuousClock.now
        quitting = quitting.filter { pid, asked in
            now - asked < .seconds(8) && RunningProgram.isRunning(pid)
        }

        // Every owner with a slice of its own. A part of macOS made of several processes (Spotlight's indexers) is one
        // slice, named for it, standing for all of them.
        var candidates: [AppUsage] = []
        var services: [String: Int] = [:]
        for (pid, watts) in appPower.values {
            guard quitting[pid] == nil, let info = appInfo.info(for: pid),
                !(info.bundleIdentifier.map(excludedApps.contains) ?? false)
            else { continue }
            if info.kind == .macOS, info.bundleIdentifier == nil, let index = services[info.name] {
                candidates[index].watts += watts
                candidates[index].members.append(pid)
                continue
            }
            if info.kind == .macOS, info.bundleIdentifier == nil { services[info.name] = candidates.count }
            candidates.append(
                AppUsage(
                    id: pid, name: info.name, bundleIdentifier: info.bundleIdentifier, icon: info.icon, tint: info.tint, watts: watts,
                    kind: info.kind, isCommand: info.isCommand, detail: info.detail, members: [pid]))
        }
        // A service's slice is named for its busiest process, but keeps the ID it had while that process is still one of
        // its own, so it stays the same slice from one sample to the next as its processes take turns being busiest.
        let shownIDs = Set(apps.map(\.id))
        for index in candidates.indices where candidates[index].members.count > 1 {
            var members = candidates[index].members.sorted { (appPower.values[$0] ?? 0) > (appPower.values[$1] ?? 0) }
            if let kept = members.firstIndex(where: shownIDs.contains), kept > 0 { members.swapAt(0, kept) }
            let first = candidates[index]
            candidates[index] = AppUsage(
                id: members[0], name: first.name, bundleIdentifier: first.bundleIdentifier, icon: first.icon, tint: first.tint, watts: first.watts,
                kind: first.kind, isCommand: first.isCommand, detail: first.detail, members: members)
        }
        let next = Self.slices(from: candidates, shown: shownIDs, limit: maximumApps)
        sliceOwners = Set(candidates.flatMap(\.owners))
        appInfo.forget(except: Set(appPower.values.keys))
        updateSystemSlice()
        refreshInspected()

        // Keep the slices still while one is being dragged, so the drag isn't pulled out from under the pointer.
        if Self.differsVisibly(next, from: apps), !DragToQuitController.shared.isDragging { apps = next }
        // Its card closes when the app has quit, not when others overtake it.
        if let inspected, inspected.canQuit, !RunningProgram.isRunning(inspected.id) { self.inspected = nil }
        // A part of macOS keeps its card, standing for whichever of its processes is busiest now.
        if let inspected, inspected.kind == .macOS, let current = apps.first(where: { $0.name == inspected.name && $0.kind == .macOS }),
            current.owners != inspected.owners
        {
            self.inspected = current
        }
        if isWarmingUp { isWarmingUp = false }
    }

    /// The Mac's draw less everything with a slice of its own, hidden ones included: they use power, just not a slice.
    private func updateSystemSlice() {
        guard let total = systemWatts else { return }
        var named = 0.0
        for (pid, watts) in appPower.values where appInfo.info(for: pid) != nil { named += watts }
        let next = max(total - named, 0)
        if DisplayThreshold.watts.isVisible(from: systemSliceWatts, to: next) { systemSliceWatts = next }
        refreshSystemBreakdown(slice: next)
    }

    /// What's in Display & System, while its card is open: macOS's processes that have no slice of their own, by name,
    /// and what's left once they're counted, the screen and the rest of the hardware, which aren't measured part by part.
    private func refreshSystemBreakdown(slice: Double) {
        guard isInspectingSystem else { return }
        let owners = sliceOwners
        Task { [weak self, sampler] in
            let processes = await sampler.processes(notOf: owners, limit: 40)
            guard let self, isInspectingSystem else { return }
            let listed = Array(processes.filter { $0.watts >= 0.01 }.prefix(6))
            let processWatts = processes.reduce(0) { $0 + $1.watts }
            let next = SystemBreakdown(processes: listed, hardwareWatts: max(slice - processWatts, 0))
            if next.differsVisibly(from: systemBreakdown) { systemBreakdown = next }
        }
    }

    /// The inspected app's processes, from the sample just taken (nothing more is measured).
    private func refreshInspected() {
        guard let inspected else { return }
        let pid = inspected.id
        let owners = inspected.owners
        Task { [weak self, sampler] in
            let processes = await sampler.processes(ofAny: owners)
            guard let self, inspectedApp == pid else { return }
            let changed =
                processes.map(\.pid) != inspectedProcesses.map(\.pid)
                || zip(processes, inspectedProcesses).contains { DisplayThreshold.watts.isVisible(from: $1.watts, to: $0.watts) }
            if changed { inspectedProcesses = processes }
        }
    }

    /// The apps that get a slice, busiest first. One already shown keeps its slice until it's clearly overtaken (by a
    /// quarter) or clearly idle (half the minimum), so two apps drawing about the same don't trade places in and out of
    /// the battery every sample: each trade redrew and animated the whole panel.
    private static func slices(from candidates: [AppUsage], shown: Set<AppUsage.ID>, limit: Int) -> [AppUsage] {
        func rank(_ app: AppUsage) -> Double { shown.contains(app.id) ? app.watts * 1.25 : app.watts }
        let kept = candidates.filter { $0.watts >= (shown.contains($0.id) ? minimumWatts / 2 : minimumWatts) }
        return kept.sorted { rank($0) > rank($1) }.prefix(limit).sorted { $0.watts > $1.watts }
    }

    /// Other apps, another order, or an app's power moved enough to show.
    private static func differsVisibly(_ next: [AppUsage], from shown: [AppUsage]) -> Bool {
        guard next.count == shown.count else { return true }
        return zip(next, shown).contains { new, old in
            new.id != old.id || new.name != old.name || DisplayThreshold.watts.isVisible(from: old.watts, to: new.watts)
        }
    }
}

/// Display & System, taken apart as far as it can be.
struct SystemBreakdown: Equatable {
    /// macOS's processes with no slice of their own, busiest first.
    var processes: [ProcessEnergy]
    /// What's left: the screen, Wi‑Fi, memory and the rest of the hardware, which macOS doesn't report part by part.
    var hardwareWatts: Double

    func differsVisibly(from other: SystemBreakdown?) -> Bool {
        guard let other else { return true }
        return processes.map(\.pid) != other.processes.map(\.pid)
            || zip(processes, other.processes).contains { DisplayThreshold.watts.isVisible(from: $1.watts, to: $0.watts) }
            || DisplayThreshold.watts.isVisible(from: other.hardwareWatts, to: hardwareWatts)
    }
}

/// An app (or program) that didn't quit when asked.
struct QuitRefusal: Equatable {
    let id: pid_t
    let name: String
    let icon: NSImage
    var isApp = true
}
