import Foundation

/// How deep the battery goes: how far each discharge took it, and the partial discharges each charge cycle is made of.
///
/// A charge cycle is a whole battery used, in one go or in pieces: 40% one day and 60% the next is one cycle.
/// Shallow discharges are kinder to a lithium-ion battery than deep ones, cycle for cycle.
public struct DischargeDepth: Sendable, Equatable {
    /// A tenth of the battery's range: 0–10, 10–20, … 90–100 percentage points.
    public struct Bucket: Sendable, Equatable, Identifiable {
        /// The bucket's lower end, 0, 10, … 90.
        public let from: Int
        public var count = 0

        public var id: Int { from }
        public var to: Int { from + DischargeDepth.bucketSize }
    }

    /// One charge cycle's worth of discharges.
    public struct Cycle: Sendable, Equatable, Identifiable {
        /// Counting back from the newest: 0 is the cycle under way.
        public let id: Int
        /// The percentage points each discharge added, in order: they add up to 100, but for the cycle under way.
        public var parts: [Int] = []

        public var total: Int { parts.reduce(0, +) }
        public var isComplete: Bool { total >= 100 }
    }

    static let bucketSize = 10
    /// The cycles shown, newest first.
    static let cyclesShown = 6

    public let buckets: [Bucket]
    public let discharges: Int
    /// The average depth, in percentage points.
    public let averageDepth: Double?
    /// The newest cycles, the one under way first.
    public let cycles: [Cycle]
    /// The share of discharges that went below 20%, the deep ones, 0–1.
    public let deepShare: Double?

    /// Below this level, a discharge counts as deep.
    public static let deepBelow = 20

    public init(discharges all: [LongevityLog.Discharge], from start: Date = .distantPast, to end: Date = .distantFuture) {
        let shown = all.filter { $0.end > start && $0.start < end }
        var buckets = stride(from: 0, to: 100, by: Self.bucketSize).map { Bucket(from: $0) }
        for discharge in shown {
            let index = min(discharge.depth / Self.bucketSize, buckets.count - 1)
            buckets[index].count += 1
        }
        self.buckets = buckets
        discharges = shown.count
        averageDepth = shown.isEmpty ? nil : Double(shown.map(\.depth).reduce(0, +)) / Double(shown.count)
        deepShare = shown.isEmpty ? nil : Double(shown.filter { $0.to < Self.deepBelow }.count) / Double(shown.count)
        cycles = Self.cycles(from: all)
    }

    public var isEmpty: Bool { discharges == 0 }

    /// Every discharge, oldest first, poured into cycles of 100 points: a discharge that crosses into the next cycle is
    /// split between the two. Only the newest few are kept.
    static func cycles(from discharges: [LongevityLog.Discharge]) -> [Cycle] {
        var cycles: [[Int]] = [[]]
        var room = 100
        for discharge in discharges {
            var depth = discharge.depth
            while depth > 0 {
                let part = min(depth, room)
                cycles[cycles.count - 1].append(part)
                depth -= part
                room -= part
                if room == 0 {
                    cycles.append([])
                    room = 100
                }
            }
        }
        if cycles.last?.isEmpty == true, cycles.count > 1 { cycles.removeLast() }
        return cycles.reversed().prefix(Self.cyclesShown).enumerated().map { Cycle(id: $0.offset, parts: $0.element) }
    }
}
