import Foundation

/// How worn the battery is: what System Settings › Battery › Battery Health shows.
public struct BatteryHealth: Sendable, Equatable {
    public enum Condition: Sendable, Equatable {
        case normal
        /// macOS recommends having the battery serviced.
        case serviceRecommended
    }

    public var condition: Condition?
    /// How much charge the battery holds compared with when it was new, 0–1.
    public var maximumCapacity: Double?
    public var cycleCount: Int?

    public init(condition: Condition?, maximumCapacity: Double?, cycleCount: Int?) {
        self.condition = condition
        self.maximumCapacity = maximumCapacity.map { min(max($0, 0), 1.5) }
        self.cycleCount = cycleCount
    }

    /// Nothing worth showing.
    public var isEmpty: Bool { condition == nil && maximumCapacity == nil && cycleCount == nil }
}
