import BatteryKit
import SwiftUI

extension WakeReason {
    /// What woke the Mac, named for people: also used within a sentence, after a colon.
    var title: String {
        switch self {
        case .network: String(localized: "Network")
        case .bluetooth: String(localized: "Bluetooth")
        case .scheduled: String(localized: "Scheduled upkeep")
        case .charger: String(localized: "Charger")
        case .lid: String(localized: "Lid opened")
        case .person: String(localized: "Keyboard, trackpad or power button")
        case .other: String(localized: "Something else")
        }
    }

    /// What's behind it, and what to do about it where there's something.
    var detail: String {
        switch self {
        case .network: String(localized: "Notifications, and other devices asking for your Mac. Less of it with Wake for Network Access off.")
        case .bluetooth: String(localized: "A mouse, keyboard, headphones or phone nearby.")
        case .scheduled: String(localized: "macOS checking mail, backing up and tidying, known as Power Nap.")
        case .charger: String(localized: "It was connected or disconnected.")
        case .lid: String(localized: "The lid was opened.")
        case .person: String(localized: "Someone used the Mac.")
        case .other: String(localized: "macOS didn't say anything more about it.")
        }
    }

    var symbol: String {
        switch self {
        case .network: "wifi"
        case .bluetooth: "wave.3.right"
        case .scheduled: "clock.fill"
        case .charger: "powerplug.fill"
        case .lid: "laptopcomputer"
        case .person: "keyboard.fill"
        case .other: "questionmark"
        }
    }

    var color: Color {
        switch self {
        case .network: .blue
        case .bluetooth: .indigo
        case .scheduled: .orange
        case .charger: .green
        case .lid, .person: .pink
        case .other: .gray
        }
    }
}

enum WakeText {
    /// "It woke 212 times, mostly for this: Network." `nil` when hardly anything did.
    static func sentence(_ wakes: WakeTimeline) -> String? {
        guard wakes.count > 1, let main = WakeTimeline.totals(of: [wakes]).first else { return nil }
        return String(localized: "It woke \(wakes.count) times, mostly for this: \(main.reason.title).")
    }

    /// "212 wakes", or "1 wake".
    static func count(_ count: Int) -> String {
        count == 1 ? String(localized: "1 wake") : String(localized: "\(count) wakes")
    }

    /// "40s", "12m", "1h 5m": wakes last seconds, which ``DurationText`` would round up to a minute.
    static func awake(_ seconds: TimeInterval) -> String {
        seconds < 60 ? Duration.seconds(max(seconds.rounded(), 1)).formatted(.units(allowed: [.seconds], width: .narrow)) : DurationText.short(seconds)
    }
}
