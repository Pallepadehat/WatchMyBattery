import Foundation

/// A WatchMyBattery Pro license as this Mac keeps it: the key bought from Polar, the activation that ties it to this
/// Mac, and when Polar last said it was good.
///
/// Nothing here is secret. Polar's license endpoints for apps take no token, only the key and the organization's
/// (public) ID, so the app and its source carry nothing that would let anyone else make or check keys.
public struct ProLicenseRecord: Codable, Equatable, Sendable {
    public var key: String
    /// The activation that reserves one of the key's Macs for this one; `nil` when the key doesn't limit Macs.
    public var activationID: String?
    /// The key as Polar shows it to people, with most of it hidden (`****-A1B2C3`).
    public var displayKey: String
    /// The last time Polar said the key is good.
    public var lastValidated: Date
    /// When the key stops working; `nil` for one that never does (a one-time purchase).
    public var expiresAt: Date?

    public init(key: String, activationID: String?, displayKey: String, lastValidated: Date, expiresAt: Date?) {
        self.key = key
        self.activationID = activationID
        self.displayKey = displayKey
        self.lastValidated = lastValidated
        self.expiresAt = expiresAt
    }
}

/// What Polar said when asked about a key.
public enum ProLicenseCheck: Equatable, Sendable {
    /// Good, and until when (`nil` for always).
    case valid(expiresAt: Date?)
    /// Not found, revoked, disabled, expired, or for another Mac's activation.
    case invalid
    /// Polar couldn't be reached, or answered with something other than yes or no.
    case unreachable
}

/// When a license counts, and when to ask Polar again.
///
/// Pro unlocks right after Polar says yes, and stays unlocked offline for a good while: a Mac on a plane, or one
/// that's simply never online, shouldn't lose its look. Only a definite no from Polar (a refund, a revoked key) locks
/// it again, and even then nothing is lost: the choices are kept, and come back with a key that's good.
public enum ProLicensePolicy {
    /// Ask Polar again this long after it last said yes.
    public static let recheckAfter: TimeInterval = 3 * 24 * 3600
    /// Stay unlocked this long without hearing from Polar.
    public static let offlineGrace: TimeInterval = 60 * 24 * 3600

    /// Whether Pro is unlocked with this license, now.
    public static func isUnlocked(_ record: ProLicenseRecord?, now: Date) -> Bool {
        guard let record else { return false }
        if let expiresAt = record.expiresAt, expiresAt <= now { return false }
        // A clock set back before the last check doesn't lock anyone out.
        return now.timeIntervalSince(record.lastValidated) < offlineGrace
    }

    /// Whether it's time to ask Polar about the key again.
    public static func needsCheck(_ record: ProLicenseRecord, now: Date) -> Bool {
        let since = now.timeIntervalSince(record.lastValidated)
        return since >= recheckAfter || since < 0
    }

    /// The license after hearing from Polar: renewed when it's good, gone when it's not, as it was when there was no
    /// answer.
    public static func apply(_ check: ProLicenseCheck, to record: ProLicenseRecord, now: Date) -> ProLicenseRecord? {
        switch check {
        case .valid(let expiresAt):
            var renewed = record
            renewed.lastValidated = now
            renewed.expiresAt = expiresAt
            return renewed
        case .invalid:
            return nil
        case .unreachable:
            return record
        }
    }

    /// A key as typed or pasted: without the spaces, line breaks and quotes that come along when it's copied from an
    /// email.
    public static func cleanedKey(_ typed: String) -> String {
        typed.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'“”‘’")))
    }
}
