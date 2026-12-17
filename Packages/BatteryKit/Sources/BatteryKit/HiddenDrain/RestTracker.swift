import Foundation

/// What the Mac is doing, as far as its screen and lid say.
public enum RestState: String, Codable, Sendable, CaseIterable {
    /// The display is on (its own, or an external one with the lid closed).
    case inUse
    /// The display is off with the lid open, awake or asleep.
    case displayOff
    /// The lid is closed and the display off, awake or asleep.
    case lidClosed

    public init(isDisplayOn: Bool, isLidClosed: Bool) {
        self = isDisplayOn ? .inUse : isLidClosed ? .lidClosed : .displayOff
    }
}

/// The battery used in one ``RestState``, on battery.
public struct RestUse: Codable, Sendable, Equatable {
    public var seconds: TimeInterval = 0
    /// Percentage points of the battery.
    public var points: Double = 0

    public init(seconds: TimeInterval = 0, points: Double = 0) {
        self.seconds = seconds
        self.points = points
    }

    /// Less than this says nothing about a rate.
    public static let shortestMeaningful: TimeInterval = 30 * 60

    public var perHour: Double? {
        seconds >= Self.shortestMeaningful ? max(points, 0) / (seconds / 3600) : nil
    }

    public static func + (lhs: RestUse, rhs: RestUse) -> RestUse {
        RestUse(seconds: lhs.seconds + rhs.seconds, points: lhs.points + rhs.points)
    }
}

/// Follows the level through the display going off, the lid closing and sleeping, so each gets the battery it used.
///
/// It's told whenever one of those changes, and every few minutes besides, and credits the stretch since the last time to
/// what the Mac was doing during it. Nothing is measured for it.
public struct RestTracker: Sendable, Equatable {
    struct Moment: Sendable, Equatable {
        var date: Date
        var state: RestState
        var level: Double
        var isPluggedIn: Bool
    }

    private(set) var last: Moment?

    /// Plugged in at the end of a longer stretch than this, there's no telling how much of it was on battery.
    static let longestEndingPluggedIn: TimeInterval = 10 * 60
    /// The battery's own level wobbles by about this much. Higher than that and it charged meanwhile.
    static let wobble = 0.5

    public init() {}

    /// Notes the moment, and returns the stretch that ended with it; `nil` when it wasn't on battery.
    public mutating func note(_ state: RestState, level: Double, isPluggedIn: Bool, at date: Date) -> (state: RestState, use: RestUse)? {
        defer { last = Moment(date: date, state: state, level: level, isPluggedIn: isPluggedIn) }
        guard let last, !last.isPluggedIn else { return nil }
        let seconds = date.timeIntervalSince(last.date)
        guard seconds > 0, !isPluggedIn || seconds <= Self.longestEndingPluggedIn, level <= last.level + Self.wobble else { return nil }
        return (last.state, RestUse(seconds: seconds, points: last.level - level))
    }

    /// Forgets where it was, for when nothing was watched for a while.
    public mutating func reset() {
        last = nil
    }
}
