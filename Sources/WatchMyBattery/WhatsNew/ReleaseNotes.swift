import BatteryKit
import Foundation
import SwiftUI

/// What one release brings, as What's New shows it after an update: a line about the release, and the features
/// worth knowing about, each with a switch to turn it on, or a way to its place in Settings.
///
/// Only releases with something to turn on or find need notes. A release without any shows nothing.
struct ReleaseNotes: Identifiable {
    let version: ReleaseVersion
    let headline: LocalizedStringResource
    let features: [Feature]

    var id: ReleaseVersion { version }

    struct Feature: Identifiable {
        let symbol: String
        let color: Color
        let title: LocalizedStringResource
        let detail: LocalizedStringResource
        var action: Action?

        var id: String { String(localized: title) }
    }

    /// What a feature's row offers.
    enum Action {
        /// A switch for a setting, applied the moment it's flipped.
        case toggle(ReferenceWritableKeyPath<AppSettings, Bool>)
        /// A switch for a notification, which asks for permission to send notifications when it's turned on.
        case notificationToggle(ReferenceWritableKeyPath<AppSettings, Bool>)
        /// A button to its pane in Settings, for what takes more than a switch.
        case openSettings(SettingsPane)
    }
}

extension ReleaseNotes {
    /// Every release's notes, newest first. Add the coming release's at the top, as part of the work that adds what
    /// it describes. Keep each one short: three or four features, the ones people would otherwise miss.
    static let all: [ReleaseNotes] = [
        ReleaseNotes(
            version: ReleaseVersion(0, 7, 0),
            headline: "A few things you might have missed, ready to turn on.",
            features: [
                Feature(
                    symbol: "calendar", color: .indigo, title: "Weekly Summary",
                    detail: "A note on Monday morning with how the battery did the week before.",
                    action: .notificationToggle(\.notifiesWeeklySummary)),
                Feature(
                    symbol: "bell.and.waves.left.and.right.fill", color: .pink, title: "Charging Chime",
                    detail: "A sound as you plug in and unplug.", action: .toggle(\.playsChargingChime)),
                Feature(
                    symbol: "wand.and.stars", color: .purple, title: "Rules",
                    detail: "Let WatchMyBattery act on its own: Low Power Mode when it runs low, quitting an app on battery, and more.",
                    action: .openSettings(.rules)),
                Feature(
                    symbol: "arrow.triangle.2.circlepath", color: .blue, title: "Update Checks",
                    detail: "Choose how often WatchMyBattery looks for a new version.", action: .openSettings(.updates)),
            ])
    ]

    /// The release before What's New existed. Someone updating from it (or older) has no version on record yet, so
    /// this stands in for it.
    static let lastVersionWithoutWhatsNew = ReleaseVersion(0, 6, 2)

    /// The notes due when moving from `lastSeen` to `current`, newest first.
    static func due(lastSeen: ReleaseVersion, current: ReleaseVersion) -> [ReleaseNotes] {
        let versions = WhatsNewSchedule.due(all.map(\.version), lastSeen: lastSeen, current: current)
        return versions.compactMap { version in all.first { $0.version == version } }
    }
}

extension ReleaseVersion {
    /// The version of WatchMyBattery that's running.
    static var running: ReleaseVersion? {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(ReleaseVersion.init)
    }

    /// As people read it: `0.7` rather than `0.7.0`.
    var displayName: String {
        patch == 0 ? "\(major).\(minor)" : description
    }
}
