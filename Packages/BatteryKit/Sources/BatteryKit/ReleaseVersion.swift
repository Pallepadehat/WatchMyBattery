/// A version of the app, like `0.6.2`, compared part by part, so `0.10.0` comes after `0.9.1`.
///
/// Missing parts count as zero (`0.7` is `0.7.0`), and anything after the numbers, like `-beta`, is ignored.
public struct ReleaseVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(_ major: Int, _ minor: Int = 0, _ patch: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// `nil` unless the text starts with a number.
    public init?(_ text: String) {
        let numbers = text.prefix { $0.isNumber || $0 == "." }.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard let major = numbers.first ?? nil else { return nil }
        let rest = numbers.dropFirst().map { $0 ?? 0 }
        self.init(major, rest.first ?? 0, rest.dropFirst().first ?? 0)
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

/// Which "What's New" notes someone should see after an update: those of every release after the one they last saw,
/// up to the one they're running. Each is shown once.
public enum WhatsNewSchedule {
    /// The versions with notes, newest first, that are due when moving from `lastSeen` to `current`.
    ///
    /// - Parameters:
    ///   - available: every version that has notes.
    ///   - lastSeen: the version whose notes were last shown (or the version running when notes were last due).
    ///   - current: the version running now.
    public static func due(_ available: some Sequence<ReleaseVersion>, lastSeen: ReleaseVersion, current: ReleaseVersion) -> [ReleaseVersion] {
        available.filter { $0 > lastSeen && $0 <= current }.sorted(by: >)
    }
}
