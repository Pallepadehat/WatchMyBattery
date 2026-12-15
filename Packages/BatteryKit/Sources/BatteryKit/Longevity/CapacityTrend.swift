import Foundation

/// Where the battery's maximum capacity is headed, from how it has moved day by day: "at this rate, about 80% in March
/// 2028", with the cycles it goes through a month and the wear every hundred cycles bring.
///
/// A straight line through the last year of health days, against time and against cycles. Capacity doesn't fall in a
/// straight line over a battery's whole life, but over a year or two it's close, and the line is redrawn every day.
public struct CapacityTrend: Sendable, Equatable {
    /// When the capacity reaches ``threshold``.
    public enum Outlook: Sendable, Equatable {
        /// About then, at the pace of the last months.
        case reaches(Date)
        /// Already at or below it.
        case reached
        /// It isn't falling, or so slowly that it wouldn't get there for decades.
        case steady
        /// Not enough history yet to tell.
        case unknown
    }

    /// The capacity Apple considers worn enough to replace a battery under warranty, and that "service recommended"
    /// usually comes with.
    public static let threshold = 0.8
    /// The history it needs before it says anything: capacity moves in whole percentages, a few a year.
    static let minimumSpan: TimeInterval = 30 * 24 * 3600
    /// Only the last year counts: a battery's pace changes as it ages.
    static let window: TimeInterval = 365 * 24 * 3600
    /// Further out than this isn't a forecast.
    static let horizon: TimeInterval = 15 * 365 * 24 * 3600
    static let month: TimeInterval = 365.25 / 12 * 24 * 3600

    /// The latest maximum capacity, 0–1.
    public let capacity: Double?
    public let outlook: Outlook
    /// Points of capacity (0–1) lost a month, positive for wear.
    public let wearPerMonth: Double?
    /// Charge cycles a month.
    public let cyclesPerMonth: Double?
    /// Points of capacity (0–1) lost every hundred cycles.
    public let wearPer100Cycles: Double?

    public init(health: [BatteryVitals.HealthDay], now: Date = Date()) {
        let recent = health.filter { $0.day >= now.addingTimeInterval(-Self.window) && $0.day <= now }
        let capacities = recent.compactMap { day in day.maximumCapacity.map { (day.day.timeIntervalSince1970, $0) } }
        let cycles = recent.compactMap { day in day.cycleCount.map { (day.day.timeIntervalSince1970, Double($0)) } }
        capacity = health.last { $0.maximumCapacity != nil }?.maximumCapacity

        let capacitySlope = Self.spansEnough(capacities) ? Self.slope(capacities) : nil
        let cycleSlope = Self.spansEnough(cycles) ? Self.slope(cycles) : nil
        wearPerMonth = capacitySlope.map { -$0 * Self.month }
        cyclesPerMonth = cycleSlope.map { max($0 * Self.month, 0) }

        // Wear against cycles: the capacity on each day there's both, against that day's cycle count.
        let byCycle = recent.compactMap { day -> (Double, Double)? in
            guard let capacity = day.maximumCapacity, let cycles = day.cycleCount else { return nil }
            return (Double(cycles), capacity)
        }
        if let first = byCycle.first?.0, let last = byCycle.last?.0, last - first >= 10, let slope = Self.slope(byCycle) {
            wearPer100Cycles = -slope * 100
        } else {
            wearPer100Cycles = nil
        }

        guard let capacity else {
            outlook = .unknown
            return
        }
        if capacity <= Self.threshold {
            outlook = .reached
        } else if let capacitySlope, let fit = Self.line(capacities) {
            // Along the fitted line, from where it stands today, rather than from the latest whole percentage.
            let today = fit.intercept + fit.slope * now.timeIntervalSince1970
            let seconds = capacitySlope < 0 ? (Self.threshold - today) / capacitySlope : .infinity
            outlook = seconds.isFinite && seconds > 0 && seconds < Self.horizon ? .reaches(now.addingTimeInterval(seconds)) : .steady
        } else {
            outlook = .unknown
        }
    }

    private static func spansEnough(_ points: [(Double, Double)]) -> Bool {
        guard let first = points.first?.0, let last = points.last?.0 else { return false }
        return points.count >= 5 && last - first >= minimumSpan
    }

    static func slope(_ points: [(Double, Double)]) -> Double? { line(points)?.slope }

    /// The least-squares line through the points.
    static func line(_ points: [(Double, Double)]) -> (slope: Double, intercept: Double)? {
        guard points.count >= 2 else { return nil }
        let count = Double(points.count)
        let meanX = points.map(\.0).reduce(0, +) / count
        let meanY = points.map(\.1).reduce(0, +) / count
        var covariance = 0.0
        var variance = 0.0
        for (x, y) in points {
            covariance += (x - meanX) * (y - meanY)
            variance += (x - meanX) * (x - meanX)
        }
        guard variance > 0 else { return nil }
        let slope = covariance / variance
        return (slope, meanY - slope * meanX)
    }
}
