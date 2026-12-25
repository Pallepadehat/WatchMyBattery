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
        /// A button to its pane in Settings (and its tab, in Stats), for what takes more than a switch.
        case openSettings(SettingsPane, tab: StatsTab? = nil)
    }
}

extension ReleaseNotes {
    /// Every release's notes, newest first. Add the coming release's at the top, as part of the work that adds what
    /// it describes. Keep each one short: three or four features, the ones people would otherwise miss.
    static let all: [ReleaseNotes] = [
        ReleaseNotes(
            version: ReleaseVersion(0, 8, 2),
            headline: "As much or as little as you like. Leave out what you don't use, and it's gone.",
            features: [
                Feature(
                    symbol: "switch.2", color: .purple, title: "Choose Your Features",
                    detail: "Keep just the battery, or switch history, accessories, sleep and the rest on and off one by one. Nothing changes until you do.",
                    action: .openSettings(.features)),
                Feature(
                    symbol: "sparkles", color: .green, title: "A New Setup",
                    detail: "Shorter and friendlier, and it starts with how much you want. Go through it again from General.",
                    action: .openSettings(.general)),
            ]),
        ReleaseNotes(
            version: ReleaseVersion(0, 8, 1),
            headline: "The panel, your way: as little or as much as you like, in the order you like.",
            features: [
                Feature(
                    symbol: "slider.horizontal.3", color: .blue, title: "Edit Panel",
                    detail: "Drag its parts into place, hide what you don't need, or start from Minimal. It's at the bottom of the panel, too.",
                    action: .openSettings(.panel))
            ]),
        ReleaseNotes(
            version: ReleaseVersion(0, 8, 0),
            headline: "What uses your battery while you're not looking: asleep, with the lid closed, and in the background.",
            features: [
                Feature(
                    symbol: "moon.zzz.fill", color: .purple, title: "What Woke Your Mac",
                    detail: "The reason for each wake while it slept, how long it stayed up and what the battery lost.",
                    action: .openSettings(.stats, tab: .sleep)),
                Feature(
                    symbol: "gearshape.2.fill", color: .teal, title: "Helpers and Wakeups",
                    detail: "What the helpers running by themselves cost, which app installed them, and what never lets the processor rest.",
                    action: .openSettings(.stats, tab: .background)),
                Feature(
                    symbol: "cup.and.saucer.fill", color: .brown, title: "Kept Awake for Hours",
                    detail: "A heads-up when an app you're not using has kept your Mac awake on battery for hours.",
                    action: .notificationToggle(\.notifiesWhenKeptAwake)),
            ]),
        ReleaseNotes(
            version: ReleaseVersion(0, 7, 0),
            headline: "How your battery is ageing, and what you can do about it, in Stats › Health.",
            features: [
                Feature(
                    symbol: "battery.100percent", color: .green, title: "Capacity",
                    detail: "What the battery was made to hold and holds now, in mAh and Wh, and about when it reaches 80 percent.",
                    action: .openSettings(.stats, tab: .health)),
                Feature(
                    symbol: "flame.fill", color: .red, title: "Stress",
                    detail: "How long it sits full or warm each day, how deep it goes, and what the charge limit saved.",
                    action: .openSettings(.stats, tab: .health)),
                Feature(
                    symbol: "square.split.1x2.fill", color: .indigo, title: "Cells Drifting Apart",
                    detail: "A heads-up when the battery's cells drift apart at rest, an early sign of a weak cell.",
                    action: .notificationToggle(\.notifiesAboutCellBalance)),
                Feature(
                    symbol: "calendar", color: .orange, title: "Weekly Summary",
                    detail: "A note on Monday morning with how the battery did the week before.",
                    action: .notificationToggle(\.notifiesWeeklySummary)),
            ]),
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
