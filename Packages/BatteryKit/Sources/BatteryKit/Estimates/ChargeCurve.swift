import Foundation

/// How this battery's charging slows down as it fills: for each band of five percent, how many times longer a percent
/// takes than it does lower down, where it charges at full speed. Batteries take charge quickly to about 80% and more
/// and more slowly after, but how much more slowly differs from one Mac (and one battery's age) to the next, so it's
/// learned from the Mac's own charges, a little from each one.
///
/// It learns from the level readings the history already has (macOS reports each percent as it comes), once a charge
/// is over: a percent that took four minutes at 90%, against a minute and a half each at 40–70%, is 2.7 times as slow.
/// Until a band has been seen a couple of times, a typical lithium‑ion curve stands in for it.
public struct ChargeCurve: Codable, Sendable, Equatable {
    /// Learned slowness for each band, 1 at full speed; `nil` until seen.
    public private(set) var learned: [Double?]
    /// How many charges taught each band.
    public private(set) var charges: [Int]
    /// The last level reading learned from, so no charge is learned twice.
    public private(set) var learnedUntil: Date?

    public static let bandWidth = 5
    public static let bandCount = 100 / bandWidth

    /// A typical battery: full speed to 80%, then slower and slower to full.
    public static let typical: [Double] = (0..<bandCount).map { band in
        switch band * bandWidth {
        case ..<80: 1
        case 80..<85: 1.4
        case 85..<90: 1.9
        case 90..<95: 2.7
        default: 4
        }
    }

    /// A band is trusted alone once this many charges taught it; before that, it's an average with the typical curve.
    public static let chargesToTrust = 2
    /// How much a new charge moves what's learned: recent charges count more, as a battery changes with age.
    static let learningRate = 0.35
    /// A step longer than this isn't one percent of steady charging: the Mac slept, or charging paused.
    static let longestStep: TimeInterval = 20 * 60
    /// The pace at full speed is measured below this level.
    static let fullSpeedBelow = 78
    /// And needs this many percents there to go on.
    static let fullSpeedSteps = 3

    public init() {
        learned = Array(repeating: nil, count: Self.bandCount)
        charges = Array(repeating: 0, count: Self.bandCount)
    }

    /// How many times slower than full speed a percent from `level` charges.
    public func slowness(at level: Int) -> Double {
        let band = min(max(level, 0) / Self.bandWidth, Self.bandCount - 1)
        guard let learned = learned[band] else { return Self.typical[band] }
        return charges[band] >= Self.chargesToTrust ? learned : (learned + Self.typical[band]) / 2
    }

    /// Learned from at least two charges above 80%, where it matters.
    public var isLearned: Bool {
        (80 / Self.bandWidth..<Self.bandCount).contains { charges[$0] >= Self.chargesToTrust }
    }

    /// Learns from the charges in `levels` (the history's level readings, in date order) since the last time: each
    /// stretch on the charger, paced by all of its percents at full speed, teaches the bands its new percents are in.
    public mutating func learn(from levels: [BatteryHistory.LevelPoint]) {
        guard let last = levels.last else { return }
        for stretch in Self.steps(in: levels) {
            let fresh = stretch.filter { step in learnedUntil.map { step.end > $0 } ?? true }
            if !fresh.isEmpty { learn(fresh, pacedBy: stretch) }
        }
        learnedUntil = max(learnedUntil ?? last.date, last.date)
    }

    /// One percent of charging: from `level` to the next, taking `seconds`, ending at `end`.
    struct Step: Equatable {
        let level: Int
        let seconds: TimeInterval
        let end: Date
    }

    /// Each stretch on the charger in `levels`, as its whole steps of one percent. A stretch's first step is left
    /// out: it was plugged in partway through a percent.
    static func steps(in levels: [BatteryHistory.LevelPoint]) -> [[Step]] {
        var stretches: [[Step]] = []
        var current: [Step] = []
        var previous: BatteryHistory.LevelPoint?
        var isFirstOfStretch = true
        for point in levels {
            defer { previous = point }
            guard point.isPluggedIn else {
                if !current.isEmpty { stretches.append(current) }
                current = []
                isFirstOfStretch = true
                continue
            }
            guard let previous, previous.isPluggedIn else {
                isFirstOfStretch = true
                continue
            }
            let seconds = point.date.timeIntervalSince(previous.date)
            if point.percentage == previous.percentage + 1, seconds > 0, seconds <= longestStep, !isFirstOfStretch {
                current.append(Step(level: previous.percentage, seconds: seconds, end: point.date))
            }
            // Only a step up starts the clean ones: before that, the percent it was plugged in at was partly done.
            if point.percentage > previous.percentage { isFirstOfStretch = false }
        }
        if !current.isEmpty { stretches.append(current) }
        return stretches
    }

    private mutating func learn(_ steps: [Step], pacedBy stretch: [Step]) {
        let fullSpeed = stretch.filter { $0.level < Self.fullSpeedBelow }.map(\.seconds)
        guard fullSpeed.count >= Self.fullSpeedSteps, let pace = Self.median(fullSpeed), pace > 0 else { return }
        let byBand = Dictionary(grouping: steps) { min($0.level / Self.bandWidth, Self.bandCount - 1) }
        for (band, bandSteps) in byBand {
            guard let seconds = Self.median(bandSteps.map(\.seconds)) else { continue }
            let ratio = min(max(seconds / pace, 0.25), 12)
            learned[band] = learned[band].map { $0 + Self.learningRate * (ratio - $0) } ?? ratio
            charges[band] += 1
        }
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

extension ChargeCurve {
    /// Reads a curve saved with ``save(to:)``; a new one when there's none, or it can't be read.
    public static func load(from url: URL) -> ChargeCurve {
        guard let data = try? Data(contentsOf: url), let curve = try? JSONDecoder().decode(ChargeCurve.self, from: data),
            curve.learned.count == bandCount, curve.charges.count == bandCount
        else { return ChargeCurve() }
        return curve
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

/// How long until the battery reaches its target while charging, with the point where charging slows down on the way:
/// "80% in 25m, full in 1:05", or "your 85% limit at 14:20".
public struct ChargeEstimate: Sendable, Equatable {
    /// What the time is paced from.
    public enum Basis: Sendable, Equatable {
        /// This charge's own pace, from the percents it has taken so far.
        case thisCharge
        /// macOS's time to full, shaped by the curve to tell when it gets to 80%: nothing's been charged yet to pace it.
        case macOS
    }

    /// Where it's charging to: 100, or the charge limit (or Optimized Battery Charging's 80%).
    public let target: Int
    /// How long until it's there.
    public let toTarget: TimeInterval
    /// A level on the way, and how long until it gets there.
    public struct Milestone: Sendable, Equatable {
        public let level: Int
        public let time: TimeInterval

        public init(level: Int, time: TimeInterval) {
            self.level = level
            self.time = time
        }
    }

    /// Where charging slows down and how long until it gets there, while that's ahead and short of the target.
    public let slowsAt: Milestone?
    /// The slowing down is learned from this battery's own charges, not typical.
    public let isLearned: Bool
    public let basis: Basis

    public init(target: Int, toTarget: TimeInterval, slowsAt: Milestone?, isLearned: Bool, basis: Basis) {
        self.target = target
        self.toTarget = toTarget
        self.slowsAt = slowsAt
        self.isLearned = isLearned
        self.basis = basis
    }

    /// Where batteries start to take charge more slowly.
    public static let slowsFrom = 80
    /// Where it's said is only worth saying when charging to this or more.
    public static let slowStretchFrom = 90
}

public enum ChargeTimeModel {
    /// The time to the target from `snapshot` at `now`; `nil` unless it's charging to a target above where it is, and
    /// there's a pace to go on.
    ///
    /// It's paced from the last few percents of this charge, each one counted at full speed by the curve, so a percent
    /// at 85% that took two minutes says the same as one at 50% that took one and a half. With none yet (just plugged
    /// in), macOS's own time to full is shared out along the curve instead.
    public static func estimate(snapshot: BatterySnapshot, history: BatteryHistory, curve: ChargeCurve, now: Date = Date()) -> ChargeEstimate? {
        guard snapshot.hasBattery, snapshot.chargeState == .charging, snapshot.percentage < snapshot.chargeTarget else { return nil }
        let level = snapshot.percentage
        let target = snapshot.chargeTarget

        // The charge under way: the readings since it was last plugged in.
        let levels = history.levels
        let since = (levels.lastIndex { !$0.isPluggedIn }).map { $0 + 1 } ?? levels.startIndex
        let thisCharge = since > levels.startIndex ? Array(levels[(since - 1)...]) : Array(levels[since...])
        let steps = (ChargeCurve.steps(in: thisCharge).last ?? []).filter { now.timeIntervalSince($0.end) <= recentWindow }.suffix(recentSteps)

        let pace: TimeInterval
        let basis: ChargeEstimate.Basis
        var spentOnThisPercent: TimeInterval = 0
        if let fullSpeed = ChargeCurve.median(steps.map { $0.seconds / curve.slowness(at: $0.level) }), let last = steps.last {
            // Since the last percent came in, this one has been under way; if that's already longer than the pace
            // says, the pace is at least that slow (charging is held back by heat, say).
            spentOnThisPercent = last.level + 1 == level ? max(now.timeIntervalSince(last.end), 0) : 0
            pace = max(fullSpeed, spentOnThisPercent / curve.slowness(at: level))
            basis = .thisCharge
        } else if let remaining = snapshot.timeRemaining, remaining > 0 {
            let weight = (level..<target).reduce(0) { $0 + curve.slowness(at: $1) }
            guard weight > 0 else { return nil }
            pace = remaining / weight
            basis = .macOS
        } else {
            return nil
        }

        /// From now until it gets to `goal`: what's left of this percent, then each percent after it.
        func time(to goal: Int) -> TimeInterval {
            guard goal > level else { return 0 }
            let thisPercent = pace * curve.slowness(at: level)
            // Never quite nothing: it's not there yet.
            var total = max(thisPercent - spentOnThisPercent, thisPercent * 0.2)
            for percent in (level + 1)..<goal { total += pace * curve.slowness(at: percent) }
            return total
        }

        let toTarget = (time(to: target) / 60).rounded() * 60
        var slowsAt: ChargeEstimate.Milestone?
        let slowsFrom = ChargeEstimate.slowsFrom
        // Only when there's a real slow stretch after it: charging to an 85% limit, it's barely slower at the end.
        if target >= ChargeEstimate.slowStretchFrom, level < slowsFrom - 1 {
            let time = (time(to: slowsFrom) / 60).rounded() * 60
            if toTarget - time >= 5 * 60 { slowsAt = .init(level: slowsFrom, time: time) }
        }
        return ChargeEstimate(target: target, toTarget: max(toTarget, 60), slowsAt: slowsAt, isLearned: curve.isLearned, basis: basis)
    }

    /// The pace is taken from percents that came in within this long.
    static let recentWindow: TimeInterval = 45 * 60
    /// And from at most this many of them.
    static let recentSteps = 5
}
