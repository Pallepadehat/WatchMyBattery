import Foundation

/// What uses the battery while you're not looking, a day at a time: how often each program wakes the processor, what
/// helpers and launch agents cost, what keeps the Mac awake, and how fast the battery goes with the display off or the
/// lid closed.
///
/// All on battery, except what keeps the Mac awake, which is followed on the adapter too.
public struct HiddenDrainLog: Codable, Sendable, Equatable {
    /// An app, or a program running by itself, over a day.
    public struct Program: Codable, Sendable, Equatable {
        public var name: String
        /// For an app's name and icon.
        public var bundleIdentifier: String?
        /// For a helper, its executable.
        public var path: String?
        /// Where a helper came from; `nil` for an app.
        public var origin: HelperOrigin?
        public var joules = 0.0
        /// How long it was measured while running.
        public var seconds = 0.0
        /// `nil` when they can't be read: another user's process.
        public var wakeups: Int?

        public init(
            name: String, bundleIdentifier: String? = nil, path: String? = nil, origin: HelperOrigin? = nil, joules: Double = 0, seconds: Double = 0,
            wakeups: Int? = nil
        ) {
            self.name = name
            self.bundleIdentifier = bundleIdentifier
            self.path = path
            self.origin = origin
            self.joules = joules
            self.seconds = seconds
            self.wakeups = wakeups
        }

        /// The same one on several days, or in several copies, is one program: an app by its identifier, a helper by its path and
        /// name (two scripts can share an interpreter).
        public var key: String { path.map { $0 + "|" + name } ?? bundleIdentifier ?? "name:" + name }
        public var isHelper: Bool { origin != nil }

        public var watts: Double { seconds > 0 ? joules / seconds : 0 }
        public var wakeupsPerSecond: Double? {
            guard let wakeups, seconds > 0 else { return nil }
            return Double(wakeups) / seconds
        }

        /// Wakes the processor all the time while doing next to nothing: what keeps the chip from resting.
        public var isRestless: Bool {
            guard let wakeupsPerSecond, seconds >= Self.shortestMeaningful else { return false }
            return wakeupsPerSecond >= Self.restlessWakeups && watts < Self.littleWork
        }

        static let restlessWakeups = 10.0
        /// Watts. An app doing something you'd notice draws more.
        static let littleWork = 0.15
        static let shortestMeaningful = 10.0 * 60

        mutating func add(_ other: Program) {
            name = other.name
            origin = other.origin ?? origin
            joules += other.joules
            seconds += other.seconds
            if let more = other.wakeups { wakeups = (wakeups ?? 0) + more }
        }
    }

    /// How long an app kept the Mac awake.
    public struct Awake: Codable, Sendable, Equatable, Identifiable {
        /// A bundle identifier, or a tool's process name.
        public var key: String
        public var name: String
        public var seconds: TimeInterval

        public init(key: String, name: String, seconds: TimeInterval) {
            self.key = key
            self.name = name
            self.seconds = seconds
        }

        public var id: String { key }
    }

    public struct Day: Codable, Sendable, Equatable {
        public let day: Date
        public var programs: [Program] = []
        public var awake: [Awake] = []
        /// By ``RestState``'s raw value, which keeps the file readable.
        public var rest: [String: RestUse] = [:]

        public init(day: Date) {
            self.day = day
        }
    }

    public private(set) var days: [Day] = []

    public static let retentionDays = 30
    /// A day that's over keeps the programs worth a place in a list: the hungriest, and those waking the processor most.
    static let keptByEnergy = 30
    static let keptByWakeups = 15

    public init(days: [Day] = []) {
        self.days = days.sorted { $0.day < $1.day }
    }

    public var isEmpty: Bool { days.isEmpty }

    // MARK: - Recording

    /// Adds a sample: each program's use over its `seconds`. Copies of the same program are counted once for the time.
    public mutating func record(_ programs: [Program], at date: Date = Date(), calendar: Calendar = .current) {
        var merged: [String: Program] = [:]
        for program in programs {
            if var known = merged[program.key] {
                let seconds = max(known.seconds, program.seconds)
                known.add(program)
                known.seconds = seconds
                merged[program.key] = known
            } else {
                merged[program.key] = program
            }
        }
        update(date, calendar) { day in
            var indices = Dictionary(uniqueKeysWithValues: day.programs.enumerated().map { ($1.key, $0) })
            for (key, program) in merged.sorted(by: { $0.key < $1.key }) {
                if let index = indices[key] {
                    day.programs[index].add(program)
                } else {
                    indices[key] = day.programs.count
                    day.programs.append(program)
                }
            }
        }
    }

    public mutating func record(awake: [Awake], at date: Date = Date(), calendar: Calendar = .current) {
        guard !awake.isEmpty else { return }
        update(date, calendar) { day in
            for entry in awake {
                if let index = day.awake.firstIndex(where: { $0.key == entry.key }) {
                    day.awake[index].name = entry.name
                    day.awake[index].seconds += entry.seconds
                } else {
                    day.awake.append(entry)
                }
            }
        }
    }

    public mutating func record(_ use: RestUse, in state: RestState, at date: Date = Date(), calendar: Calendar = .current) {
        update(date, calendar) { $0.rest[state.rawValue] = ($0.rest[state.rawValue] ?? RestUse()) + use }
    }

    public mutating func removeAll() {
        days = []
    }

    private mutating func update(_ date: Date, _ calendar: Calendar, _ change: (inout Day) -> Void) {
        let today = calendar.startOfDay(for: date)
        if let index = days.lastIndex(where: { $0.day == today }) {
            change(&days[index])
            return
        }
        // A new day: the ones before it are over.
        for index in days.indices { Self.prune(&days[index]) }
        if let cutoff = calendar.date(byAdding: .day, value: -Self.retentionDays, to: today) { days.removeAll { $0.day < cutoff } }
        var day = Day(day: today)
        change(&day)
        days.append(day)
        days.sort { $0.day < $1.day }
    }

    private static func prune(_ day: inout Day) {
        guard day.programs.count > keptByEnergy else { return }
        let hungry = day.programs.sorted { $0.joules > $1.joules }.prefix(keptByEnergy)
        let restless = day.programs.sorted { ($0.wakeupsPerSecond ?? 0) > ($1.wakeupsPerSecond ?? 0) }.prefix(keptByWakeups)
        let kept = Set((hungry + restless).map(\.key))
        day.programs.removeAll { !kept.contains($0.key) }
    }

    // MARK: - Over several days

    /// Everything from the last `days` days, today included.
    public func report(days count: Int, now: Date = Date(), calendar: Calendar = .current) -> HiddenDrainReport {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -(count - 1), to: today) ?? today
        var programs: [String: Program] = [:]
        var awake: [String: Awake] = [:]
        var rest: [RestState: RestUse] = [:]
        for day in days where day.day >= first && day.day <= today {
            for program in day.programs {
                if programs[program.key]?.add(program) == nil { programs[program.key] = program }
            }
            for entry in day.awake {
                let seconds = awake[entry.key]?.seconds ?? 0
                awake[entry.key] = Awake(key: entry.key, name: entry.name, seconds: seconds + entry.seconds)
            }
            for (name, use) in day.rest {
                if let state = RestState(rawValue: name) { rest[state] = (rest[state] ?? RestUse()) + use }
            }
        }
        return HiddenDrainReport(programs: Array(programs.values), awake: Array(awake.values), rest: rest)
    }

    // MARK: - On disk

    public static func load(from url: URL) -> HiddenDrainLog {
        JSONFile.load(from: url) ?? HiddenDrainLog()
    }

    public func save(to url: URL) throws {
        try JSONFile.save(self, to: url)
    }
}

/// ``HiddenDrainLog`` over several days, ranked.
public struct HiddenDrainReport: Sendable, Equatable {
    /// Helpers and launch agents, the ones that used the most battery first.
    public let helpers: [HiddenDrainLog.Program]
    /// Everything that woke the processor, most often first.
    public let byWakeups: [HiddenDrainLog.Program]
    /// What kept the Mac awake, longest first.
    public let awake: [HiddenDrainLog.Awake]
    public let rest: [RestState: RestUse]

    /// Fewer wakeups a second than this aren't worth a row.
    static let fewestWakeups = 0.5
    static let shortestAwake: TimeInterval = 60

    init(programs: [HiddenDrainLog.Program], awake: [HiddenDrainLog.Awake], rest: [RestState: RestUse]) {
        helpers = programs.filter { $0.isHelper && $0.joules > 0 }.sorted { ($1.joules, $0.key) < ($0.joules, $1.key) }
        byWakeups = programs.filter { ($0.wakeupsPerSecond ?? 0) >= Self.fewestWakeups && $0.seconds >= HiddenDrainLog.Program.shortestMeaningful }
            .sorted { ($1.wakeupsPerSecond ?? 0, $0.key) < ($0.wakeupsPerSecond ?? 0, $1.key) }
        self.awake = awake.filter { $0.seconds >= Self.shortestAwake }.sorted { ($1.seconds, $0.key) < ($0.seconds, $1.key) }
        self.rest = rest
    }

    /// How many times faster the battery goes in use than in `state`; `nil` until both are known, or when it barely goes at all.
    public func timesSlower(in state: RestState) -> Double? {
        guard let inUse = rest[.inUse]?.perHour, let resting = rest[state]?.perHour, resting > 0.05, inUse > resting else { return nil }
        return inUse / resting
    }
}
