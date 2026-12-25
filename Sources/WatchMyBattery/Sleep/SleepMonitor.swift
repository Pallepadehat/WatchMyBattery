import AppKit
import BatteryKit
import OSLog
import Observation

/// What the battery did while the Mac slept, and what's keeping it awake now.
///
/// "I closed the lid at 80% and woke up at 40%" usually has one of two causes: something kept the Mac from
/// sleeping at all, or something kept waking it. The first shows up as power assertions, which apps take and
/// macOS lists; the second as a sleep that used more than about 1% an hour.
///
/// macOS announces going to sleep and waking, so recording a sleep is two battery readings and costs nothing in
/// between. What woke it comes from macOS's power log, read once after each sleep. Assertions are read only while the
/// panel or Settings' Sleep pane is open, and every few minutes by ``HiddenDrainRecorder``.
@Observable
final class SleepMonitor {
    private(set) var log: SleepLog
    /// Processes keeping the Mac awake right now, read while the panel is open.
    private(set) var holders: [AwakeHolder] = []

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var tokens: [any NSObjectProtocol] = []
    @ObservationIgnored private var asleepSince: (date: Date, level: Int, isPluggedIn: Bool)?
    @ObservationIgnored private var holdersTask: Task<Void, Never>?
    /// Who's showing what keeps the Mac awake. It's read while anyone is.
    @ObservationIgnored private var viewers: Set<Viewer> = []
    @ObservationIgnored private let fileURL: URL?
    /// The sleeps whose wakes were looked for since launch, found or not.
    @ObservationIgnored private var triedWakes: Set<Date> = []
    /// macOS keeps its power log for about a week.
    private static let powerLogReach: TimeInterval = 7 * 24 * 3600

    init(fileURL: URL? = SleepMonitor.defaultFileURL) {
        // A made-up battery shouldn't end up in the real log.
        self.fileURL = LaunchOptions.pretendsBattery ? nil : fileURL
        log = self.fileURL.map(SleepLog.load(from:)) ?? SleepLog()
        log.trim()
    }

    /// `~/Library/Application Support/WatchMyBattery/Sleep.json`, or in the folder of an isolated run.
    nonisolated static var defaultFileURL: URL? { LaunchOptions.supportFolder?.appending(path: "Sleep.json") }

    func start(model: AppModel) {
        self.model = model
        let center = NSWorkspace.shared.notificationCenter
        tokens = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.willSleep() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didWake() }
            },
        ]
    }

    /// The places that list what's keeping the Mac awake.
    enum Viewer {
        case panel
        case settings
    }

    /// `viewer` is showing what's keeping the Mac awake: read it now, and every ten seconds until no one is. Each place
    /// counts on its own, so closing the panel doesn't stop Settings' list, or the other way round.
    func startReadingHolders(for viewer: Viewer) {
        viewers.insert(viewer)
        holdersTask?.cancel()
        holdersTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshHolders()
                try? await Task.sleep(for: .seconds(10), tolerance: .seconds(2))
            }
        }
    }

    func stopReadingHolders(for viewer: Viewer) {
        viewers.remove(viewer)
        guard viewers.isEmpty else { return }
        holdersTask?.cancel()
        holdersTask = nil
    }

    func clear() {
        log.removeAll()
        save()
    }

    // MARK: - Sleeping

    private func willSleep() {
        guard model?.settings.isOn(.sleep) == true else { return }
        let snapshot = PowerSourceReader.read()
        guard snapshot.hasBattery else { return }
        asleepSince = (Date(), snapshot.percentage, snapshot.isPluggedIn)
    }

    private func didWake() {
        guard let since = asleepSince else { return }
        asleepSince = nil
        let wokeAt = Date()
        // The battery's level takes a moment to catch up after waking.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            self?.finishSleep(since: since, wokeAt: wokeAt)
        }
    }

    private func finishSleep(since: (date: Date, level: Int, isPluggedIn: Bool), wokeAt: Date) {
        let snapshot = PowerSourceReader.read()
        guard snapshot.hasBattery else { return }
        let session = SleepSession(
            start: since.date, end: wokeAt, startLevel: since.level, endLevel: snapshot.percentage,
            wasPluggedIn: since.isPluggedIn || snapshot.isPluggedIn)
        guard log.record(session) else { return }
        save()
        Logger.app.notice(
            "Slept \(Int(session.duration / 60)) minutes, \(session.used.map { "used \($0)%" } ?? "on the adapter", privacy: .public)")
        Task {
            await readWakes()
            guard let model, model.settings.notifiesAboutSleepDrain, session.drain == .heavy, let used = session.used, used >= 5 else { return }
            let complete = log.sessions.first { $0.start == session.start } ?? session
            await model.notifier.notifySleepDrain(complete, typical: log.typicalPerHour)
        }
    }

    /// Fills in what woke the Mac for the sleeps that don't have it: the one that just ended, and those from before 0.8.0
    /// that macOS's power log still covers. Each is tried once per launch.
    func readWakes() async {
        guard fileURL != nil else { return }
        let oldest = Date().addingTimeInterval(-Self.powerLogReach)
        let sleeps = log.sessions.filter { $0.wakes == nil && $0.start > oldest && !triedWakes.contains($0.start) }
        guard let first = sleeps.first, let last = sleeps.last else { return }
        triedWakes.formUnion(sleeps.map(\.start))
        let found = await Task.detached(priority: .utility) { () -> [(start: Date, wakes: WakeTimeline)] in
            guard let events = PowerLogReader.events(from: first.start, to: last.end) else { return [] }
            return sleeps.compactMap { sleep in
                // Going to sleep is in the log too, so a sleep with nothing at all isn't covered by it.
                let window = sleep.start.addingTimeInterval(-60)...sleep.end.addingTimeInterval(60)
                guard events.contains(where: { window.contains($0.date) }) else { return nil }
                return (sleep.start, WakeTimeline(events: events, from: sleep.start, to: sleep.end, endLevel: sleep.endLevel))
            }
        }.value
        guard !found.isEmpty else { return }
        for (start, wakes) in found { log.setWakes(wakes, forSleepAt: start) }
        save()
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try log.save(to: fileURL)
        } catch {
            Logger.app.error("Couldn't save the sleep log: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Awake

    /// Every app or tool people know that's keeping the Mac awake now, what keeps the whole Mac awake first, then by name.
    static func currentHolders() -> [AwakeHolder] {
        var byApp: [String: AwakeHolder] = [:]
        for assertion in PowerAssertionReader.read() {
            let holder = AwakeHolder(assertion)
            guard holder.isRecognizable else { continue }
            if var existing = byApp[holder.id] {
                existing.merge(holder)
                byApp[holder.id] = existing
            } else {
                byApp[holder.id] = holder
            }
        }
        return byApp.values.sorted {
            $0.effect != $1.effect ? $0.effect > $1.effect : $0.name.localizedLowercase < $1.name.localizedLowercase
        }
    }

    private func refreshHolders() {
        let next = Self.currentHolders()
        if next != holders { holders = next }
    }

    #if DEBUG
        /// Shows a made-up log, for previews.
        func preview(_ log: SleepLog, holders: [AwakeHolder] = []) {
            self.log = log
            self.holders = holders
        }
    #endif
}
