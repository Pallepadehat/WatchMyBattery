import Foundation

/// A longevity figure day by day (a cell gap, a resistance) and how it has moved: the last week against the first one
/// on record, so a slow rise over months shows.
public struct LongevityTrend: Sendable, Equatable {
    public struct Point: Sendable, Equatable, Identifiable {
        public let day: Date
        public let mean: Double
        public let low: Double
        public let high: Double

        public var id: Date { day }
    }

    /// Every day with a reading in the stretch asked for, oldest first.
    public let points: [Point]
    /// The average of the last week with readings.
    public let recent: Double?
    /// The average of the first week on record, whatever the stretch, for how much it has changed since.
    public let first: Double?
    /// When ``first`` starts, and when ``recent`` ends.
    public let firstDay: Date?
    public let lastDay: Date?

    /// The days that sum up a week at either end.
    static let sampleDays = 7

    public init(
        days: [LongevityLog.Day], value: KeyPath<LongevityLog.Day, ReadingStats>, from start: Date = .distantPast, to end: Date = .distantFuture
    ) {
        let all = days.compactMap { day -> Point? in
            let stats = day[keyPath: value]
            guard let mean = stats.mean, let low = stats.low, let high = stats.high else { return nil }
            return Point(day: day.day, mean: mean, low: low, high: high)
        }
        points = all.filter { $0.day >= start && $0.day < end }
        let opening = all.prefix(Self.sampleDays)
        let closing = all.suffix(Self.sampleDays)
        first = opening.isEmpty ? nil : opening.map(\.mean).reduce(0, +) / Double(opening.count)
        firstDay = opening.first?.day
        lastDay = closing.last?.day
        recent = closing.isEmpty ? nil : closing.map(\.mean).reduce(0, +) / Double(closing.count)
    }

    public var isEmpty: Bool { points.isEmpty }

    /// How much it has changed since the first week on record, as a share of where it started: 0.12 is 12% higher.
    /// `nil` until there are two separate weeks to compare.
    public var change: Double? {
        guard let first, let recent, first > 0, let firstDay, let lastDay,
            lastDay.timeIntervalSince(firstDay) >= Double(2 * Self.sampleDays) * 24 * 3600
        else { return nil }
        return recent / first - 1
    }
}

/// Whether the battery's cells stay level with each other. Cells in series share every charge and discharge, so they
/// should read within a few hundredths of a volt of each other at rest; one drifting away from the others is an early
/// sign of a weak cell.
public enum CellBalance: Sendable, Equatable {
    /// Within ``unevenFrom`` of each other.
    case balanced
    /// Further apart than they should be, on average over the last few days with readings at rest.
    case uneven(gap: Double)

    /// Volts between the highest and lowest cell at rest, from which the gap is worth a heads-up.
    public static let unevenFrom = 0.05
    /// The days with readings it looks at: one uneven reading proves little, a few days of them do.
    static let recentDays = 3

    /// From the log's days; `nil` without readings at rest.
    public init?(days: [LongevityLog.Day]) {
        let recent = days.filter { !$0.cellGap.isEmpty }.suffix(Self.recentDays)
        let means = recent.compactMap(\.cellGap.mean)
        guard !means.isEmpty else { return nil }
        let gap = means.reduce(0, +) / Double(means.count)
        self = gap >= Self.unevenFrom ? .uneven(gap: gap) : .balanced
    }
}
