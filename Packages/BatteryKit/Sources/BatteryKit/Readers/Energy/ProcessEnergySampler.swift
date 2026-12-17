import Darwin
import Foundation

/// What one owner (see ``Ownership``) used over a sample.
public struct OwnerUse: Sendable, Equatable {
    public var pid: pid_t
    public var joules = 0.0
    /// How often it woke the processor from idle; `nil` for a process of another user's, whose count can't be read.
    public var wakeups: Int?

    public init(pid: pid_t, joules: Double = 0, wakeups: Int? = nil) {
        self.pid = pid
        self.joules = joules
        self.wakeups = wakeups
    }
}

/// Measures how much power each app is using, in watts.
///
/// The kernel keeps a running total of the energy every process has used
/// (`ri_energy_nj` in `proc_pid_rusage`). Each call to ``sample()`` reads
/// those totals and divides what was used since the previous call by the time
/// that passed. Those totals cover the CPU only, so the GPU's energy is added
/// on top, shared out by how long the GPU worked for each process (see
/// ``GPUEnergySampler``). Helper processes (renderers, XPC services, and so on)
/// are counted toward the app that's responsible for them, which is how
/// Activity Monitor groups them too, except that a command run in a terminal,
/// or a program running on its own, counts as itself (see ``Ownership``).
///
/// The kernel won't show an app the energy of other users' processes (macOS's
/// own: WindowServer, Spotlight, the kernel). For those, CPU time is read with
/// `ps` every few seconds, and turned into watts at the rate the readable
/// processes use energy per second of CPU (see ``CPUTimes``): an estimate,
/// marked as one, and never more than the Mac actually draws.
///
/// It's an actor so the few hundred system calls a sample takes happen off
/// the main thread.
public actor ProcessEnergySampler {
    private struct Reading {
        var energy: UInt64
        /// CPU time, in Mach time units (ticks of 41.67 ns on Apple silicon, nanoseconds on Intel).
        var cpuTime: UInt64
        /// How often it has woken the processor from idle.
        var wakeups: UInt64
        /// When the process started, which tells it apart from a later one given the same ID.
        var started: UInt64
        /// Who its energy counts toward (see ``Ownership``): its app, or the command it's part of.
        var responsiblePID: pid_t
    }

    /// One process's part of the last sample: who it counts toward, its watts, whether they're an estimate, and how often
    /// it woke the processor (`nil` when that can't be read).
    private typealias ProcessShare = (responsible: pid_t, watts: Double, isEstimated: Bool, wakeups: UInt64?)

    // MARK: - Properties

    private var previous: [pid_t: Reading] = [:]
    private var previousTime: ContinuousClock.Instant?
    private let clock = ContinuousClock()
    /// Processes we may not read (other users', the system's): about a third of them on a typical Mac. They're
    /// skipped until ``unreadableRecheck`` has passed, rather than asked again every two seconds.
    private var unreadable: [pid_t: ContinuousClock.Instant] = [:]
    /// Filled by `proc_listallpids`, kept from one sample to the next.
    private var pidBuffer: [pid_t] = []
    /// Each process's watts in the last sample, with the app responsible for it: what a slice's breakdown shows.
    private var lastProcesses: [pid_t: ProcessShare] = [:]
    /// How long the last sample covered.
    private var lastSeconds = 0.0
    /// The GPU's share of each process. Its readings are taken with the CPU's, so both cover the same span.
    private let gpu = GPUEnergySampler()

    // Processes that can't be read, measured by CPU time instead.
    private var calibration = CPUEnergyCalibration()
    /// `ps`'s last reading, and when it was taken.
    private var cpuTimes: [pid_t: Double] = [:]
    private var cpuTimesTakenAt: ContinuousClock.Instant?
    /// Each unreadable process's CPU use, in CPU seconds per second, from the last two `ps` readings.
    private var cpuRates: [pid_t: Double] = [:]
    /// Unreadable processes' owners, looked up once each.
    private var unreadableOwners: [pid_t: pid_t] = [:]
    private let systemPower = SystemPowerReader()
    /// Whether to estimate unreadable processes at all. The history, which samples every five minutes, does; so does
    /// the panel.
    private let estimatesUnreadable: Bool

    /// How long an unreadable process is skipped before it's tried again. Process IDs get reused, so an app
    /// that's given the ID of an unreadable process that just quit is measured this much later at most.
    static let unreadableRecheck: Duration = .seconds(30)
    /// `ps` is run at most this often.
    static let cpuTimesInterval: Duration = .seconds(4)
    /// The second reading comes sooner. `ps` counts in hundredths of a second, plenty over this long for anything
    /// worth a slice.
    static let firstCPUTimesInterval: Duration = .milliseconds(400)
    /// What estimated processes may claim at most: this share of what's left of the Mac's draw once the measured
    /// processes have theirs. The display, Wi‑Fi and the rest always use something.
    static let estimatedShareOfRemainder = 0.8
    private static let ticksToSeconds: Double = {
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) / 1e9
    }()

    public init(estimatesUnreadable: Bool = true) {
        self.estimatesUnreadable = estimatesUnreadable
    }

    // MARK: - Sampling

    /// Watts used by each responsible app since the last call, keyed by the
    /// app's process ID. The first call only takes a baseline and returns an
    /// empty dictionary.
    public func sample() -> [pid_t: Double] {
        let (joules, seconds) = sampleEnergy()
        guard seconds > 0.05 else { return [:] }
        return joules.mapValues { $0 / seconds }
    }

    /// Joules used by each responsible app since the last call, and the seconds
    /// that took. For sampling rarely: the kernel's totals keep counting in
    /// between, so nothing is missed except processes that came and went.
    /// The first call only takes a baseline and returns nothing.
    public func sampleEnergy() -> (joules: [pid_t: Double], seconds: Double) {
        let now = clock.now
        var current: [pid_t: Reading] = [:]
        current.reserveCapacity(previous.count + 32)
        // Rebuilt every time, so processes that are gone drop out of it.
        var stillUnreadable: [pid_t: ContinuousClock.Instant] = [:]
        stillUnreadable.reserveCapacity(unreadable.count + 16)

        let count = Self.listProcessIDs(into: &pidBuffer)
        for pid in pidBuffer.prefix(count) {
            if let since = unreadable[pid], now - since < Self.unreadableRecheck {
                stillUnreadable[pid] = since
                continue
            }
            guard let usage = Self.usage(of: pid) else {
                stillUnreadable[pid] = now
                continue
            }
            // A process's owner doesn't change, so look it up once per process. IDs get reused, though, so
            // what was found last time only holds for the same process: the same ID and the same start.
            let before = previous[pid].flatMap { $0.started == usage.started ? $0 : nil }
            let responsible = before?.responsiblePID ?? Ownership.owner(of: pid)
            current[pid] = Reading(energy: usage.energy, cpuTime: usage.cpuTime, wakeups: usage.wakeups, started: usage.started, responsiblePID: responsible)
        }
        unreadable = stillUnreadable
        let gpuJoules = gpu.sample()

        defer {
            previous = current
            previousTime = now
        }
        guard let previousTime else {
            // The first `ps` reading too, so the estimates are ready by the next sample.
            if estimatesUnreadable { refreshCPURates(now: now) }
            return ([:], 0)
        }
        let seconds = (now - previousTime).seconds
        guard seconds > 0 else { return ([:], 0) }

        var joules: [pid_t: Double] = [:]
        var processes: [pid_t: ProcessShare] = [:]
        var measuredJoules = 0.0
        var measuredCPUSeconds = 0.0
        for (pid, reading) in current {
            // A process we hadn't seen yet (or a reused PID) has no baseline to compare against.
            guard let before = previous[pid], before.started == reading.started, reading.energy >= before.energy else { continue }
            if reading.cpuTime > before.cpuTime { measuredCPUSeconds += Double(reading.cpuTime - before.cpuTime) * Self.ticksToSeconds }
            let used = reading.energy - before.energy
            let wakeups = reading.wakeups >= before.wakeups ? reading.wakeups - before.wakeups : 0
            guard used > 0 else { continue }
            let processJoules = Double(used) / 1_000_000_000
            measuredJoules += processJoules
            joules[reading.responsiblePID, default: 0] += processJoules
            processes[pid] = (reading.responsiblePID, processJoules / seconds, false, wakeups)
        }
        calibration.add(joules: measuredJoules, cpuSeconds: measuredCPUSeconds)
        if estimatesUnreadable {
            estimateUnreadable(
                stillUnreadable.keys, seconds: seconds, measuredJoules: measuredJoules, now: now, into: &joules, processes: &processes)
        }
        // The GPU's part, which the kernel's totals leave out. Other users' processes (WindowServer, mostly) get theirs
        // too, though no app does, so it stays with display and system.
        for (pid, used) in gpuJoules {
            let responsible = current[pid]?.responsiblePID ?? Ownership.owner(of: pid)
            joules[responsible, default: 0] += used
            let known = processes[pid]
            processes[pid] = (responsible, (known?.watts ?? 0) + used / seconds, known?.isEstimated ?? false, known?.wakeups)
        }
        lastProcesses = processes
        lastSeconds = seconds
        return (joules, seconds)
    }

    /// Forgets the baseline, so the next ``sample()`` starts afresh.
    public func reset() {
        previous = [:]
        previousTime = nil
        unreadable = [:]
        lastProcesses = [:]
        lastSeconds = 0
        gpu.reset()
        cpuTimes = [:]
        cpuTimesTakenAt = nil
        cpuRates = [:]
        unreadableOwners = [:]
    }

    // MARK: - Unreadable processes

    /// Adds the processes that can't be read, from their CPU time (see the type's description).
    private func estimateUnreadable(
        _ pids: Dictionary<pid_t, ContinuousClock.Instant>.Keys, seconds: Double, measuredJoules: Double, now: ContinuousClock.Instant,
        into joules: inout [pid_t: Double], processes: inout [pid_t: ProcessShare]
    ) {
        refreshCPURates(now: now)
        guard !cpuRates.isEmpty else { return }
        var estimated: [pid_t: Double] = [:]
        var total = 0.0
        for pid in pids {
            guard let rate = cpuRates[pid], rate > 0 else { continue }
            let used = rate * seconds * calibration.joulesPerCPUSecond
            estimated[pid] = used
            total += used
        }
        guard total > 0 else { return }
        // Never more than the Mac draws: what's left once the measured processes have theirs, less the display's and
        // the hardware's part. Only for a sample short enough that the draw right now stands for it.
        var scale = 1.0
        if seconds <= 30, let system = systemPower.currentWatts() {
            let remainder = max(system * seconds - measuredJoules, 0) * Self.estimatedShareOfRemainder
            if total > remainder { scale = remainder / total }
        }
        for (pid, used) in estimated {
            let owner = unreadableOwners[pid] ?? Ownership.owner(of: pid)
            unreadableOwners[pid] = owner
            joules[owner, default: 0] += used * scale
            processes[pid] = (owner, used * scale / seconds, true, nil)
        }
        unreadableOwners = unreadableOwners.filter { pids.contains($0.key) }
    }

    /// Reads `ps` again once ``cpuTimesInterval`` has passed, and works out each process's CPU use from the two readings.
    private func refreshCPURates(now: ContinuousClock.Instant) {
        // Soon after the first reading, so estimates show from the panel's first measurement; every few seconds after.
        let wait = cpuRates.isEmpty ? Self.firstCPUTimesInterval : Self.cpuTimesInterval
        if let taken = cpuTimesTakenAt, now - taken < wait { return }
        guard let times = CPUTimes.read() else { return }
        if let taken = cpuTimesTakenAt {
            let elapsed = (now - taken).seconds
            var rates: [pid_t: Double] = [:]
            for (pid, time) in times {
                // A process that's new, or a reused ID whose time went backwards, waits for the next reading.
                guard let before = cpuTimes[pid], time > before, elapsed > 0 else { continue }
                rates[pid] = (time - before) / elapsed
            }
            cpuRates = rates
        }
        cpuTimes = times
        cpuTimesTakenAt = now
    }

    // MARK: - Breakdown

    /// The processes these owners were responsible for in the last sample, hungriest first: an app itself, and the
    /// helpers, renderers and services it started, or a service with several, like Spotlight's indexers. Nothing new is
    /// measured: it's the last sample, split up.
    public func processes(ofAny owners: Set<pid_t>) -> [ProcessEnergy] {
        processes { owners.contains($0) }
    }

    /// The processes whose owner isn't one of these: what no slice accounts for, for Display & System's breakdown.
    public func processes(notOf owners: Set<pid_t>, limit: Int) -> [ProcessEnergy] {
        Array(processes { !owners.contains($0) }.prefix(limit))
    }

    private func processes(where owner: (pid_t) -> Bool) -> [ProcessEnergy] {
        lastProcesses
            .filter { owner($0.value.responsible) }
            .map { pid, value in
                ProcessEnergy(
                    pid: pid, name: ProcessName.of(pid), watts: value.watts, isApp: pid == value.responsible, isEstimated: value.isEstimated)
            }
            .sorted { $0.watts != $1.watts ? $0.watts > $1.watts : $0.pid < $1.pid }
    }

    /// The last sample by owner (an app with its helpers, or a program of its own): the joules it used and how often it
    /// woke the processor. Nothing new is measured.
    public func owners() -> [OwnerUse] {
        var owners: [pid_t: OwnerUse] = [:]
        for process in lastProcesses.values {
            var use = owners[process.responsible] ?? OwnerUse(pid: process.responsible)
            use.joules += process.watts * lastSeconds
            if let wakeups = process.wakeups { use.wakeups = (use.wakeups ?? 0) + Int(clamping: wakeups) }
            owners[process.responsible] = use
        }
        return Array(owners.values)
    }

    // MARK: - System calls

    /// Fills `pids` with every process's ID, growing it when there are more than fit, and returns how many there are.
    private static func listProcessIDs(into pids: inout [pid_t]) -> Int {
        while true {
            if pids.isEmpty {
                let estimate = proc_listallpids(nil, 0)
                guard estimate > 0 else { return 0 }
                // Leave room for processes started in the meantime.
                pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
            }
            let count = pids.withUnsafeMutableBytes { buffer in
                proc_listallpids(buffer.baseAddress, Int32(buffer.count))
            }
            guard count > 0 else { return 0 }
            // A full buffer may have cut the list short: make room and ask again.
            guard Int(count) >= pids.count else { return Int(count) }
            pids = [pid_t](repeating: 0, count: pids.count * 2)
        }
    }

    /// The process's lifetime energy use in nanojoules, and when it started, or
    /// `nil` when we may not read them (processes of other users, for example).
    private static func usage(of pid: pid_t) -> (energy: UInt64, cpuTime: UInt64, wakeups: UInt64, started: UInt64)? {
        var info = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
            }
        }
        guard result == 0 else { return nil }
        // `ri_pkg_idle_wkups` (the wake-ups that also brought the whole chip out of idle) are counted in these too.
        return (info.ri_energy_nj, info.ri_user_time &+ info.ri_system_time, info.ri_interrupt_wkups, info.ri_proc_start_abstime)
    }
}

extension Duration {
    fileprivate var seconds: Double {
        let (seconds, attoseconds) = components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
