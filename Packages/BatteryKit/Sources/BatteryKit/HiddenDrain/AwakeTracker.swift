import Foundation

/// Follows which apps keep the Mac awake, and for how long, from a look every few minutes.
public struct AwakeTracker: Sendable, Equatable {
    /// An app keeping the Mac awake when looked at.
    public struct Holder: Sendable, Equatable {
        public var key: String
        public var name: String
        /// When the longest of its requests began; it may have had others before.
        public var since: Date?

        public init(key: String, name: String, since: Date?) {
            self.key = key
            self.name = name
            self.since = since
        }
    }

    /// One app keeping the Mac awake without a break.
    public struct Hold: Sendable, Equatable {
        public var name: String
        public var seconds: TimeInterval
        var isReported = false
    }

    /// The ones going on now.
    public private(set) var holds: [String: Hold] = [:]

    public init() {}

    /// Takes what's keeping the Mac awake now, `awake` seconds (not counting sleep) after the last look, and returns how
    /// long each has since then. One that let go and asked again in between counts as having gone on.
    public mutating func note(_ holders: [Holder], awake: TimeInterval, at date: Date) -> [String: TimeInterval] {
        var added: [String: TimeInterval] = [:]
        var next: [String: Hold] = [:]
        for holder in holders {
            var seconds = max(awake, 0)
            // New since the last look: only from when it began.
            if holds[holder.key] == nil, let since = holder.since { seconds = min(seconds, max(date.timeIntervalSince(since), 0)) }
            var hold = holds[holder.key] ?? Hold(name: holder.name, seconds: 0)
            hold.seconds += seconds
            next[holder.key] = hold
            if seconds > 0 { added[holder.key] = seconds }
        }
        holds = next
        return added
    }

    /// The apps that have gone on for at least this long and haven't been reported yet, longest first.
    public func overdue(after threshold: TimeInterval) -> [(key: String, hold: Hold)] {
        holds.filter { !$0.value.isReported && $0.value.seconds >= threshold }
            .map { (key: $0.key, hold: $0.value) }
            .sorted { ($1.hold.seconds, $0.key) < ($0.hold.seconds, $1.key) }
    }

    /// It isn't reported again until it has let go.
    public mutating func markReported(_ key: String) {
        holds[key]?.isReported = true
    }

    public mutating func reset() {
        holds = [:]
    }
}
