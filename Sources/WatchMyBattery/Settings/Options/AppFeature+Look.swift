import BatteryKit
import SwiftUI

// How features and kits look and read, in Settings › Features and the setup.

extension AppFeature {
    var title: LocalizedStringKey {
        switch self {
        case .history: "Battery History"
        case .insights: "Insights"
        case .charging: "Charging"
        case .accessories: "Accessories"
        case .health: "Battery Health"
        case .sleep: "Sleep & Background"
        case .rules: "Rules"
        }
    }

    /// A few words, for the setup's tiles.
    var summary: LocalizedStringKey {
        switch self {
        case .history: "Charts, top apps and a smarter time left."
        case .insights: "When something's unusual."
        case .charging: "A charge limit and a chime."
        case .accessories: "AirPods, mouse, iPhone."
        case .health: "How well it's ageing."
        case .sleep: "What drains it unseen."
        case .rules: "“At 20%, save power.”"
        }
    }

    /// All of it, for Settings.
    var detail: LocalizedStringKey {
        switch self {
        case .history: "The last days in the panel and all of it in Stats, with the apps that used the most. The time left learns from it too."
        case .insights: "Says when the Mac uses more than usual or a new app uses a lot, and can sum up your week."
        case .charging: "The charge limit in the panel, your charging habits in Stats, and a chime. A limit you've set stays on either way."
        case .accessories: "The battery of AirPods, Magic devices, your iPhone and iPad, and the card when headphones connect."
        case .health: "Its condition, temperature and voltage in the panel, and how it ages in Stats."
        case .sleep: "What each sleep used and what woke your Mac, what keeps it awake, and what runs in the background."
        case .rules: "Does things by itself, like turning on Low Power Mode at 20%."
        }
    }

    var symbol: String {
        switch self {
        case .history: "chart.bar.xaxis"
        case .insights: "lightbulb.fill"
        case .charging: SettingsPane.charging.symbol
        case .accessories: SettingsPane.accessories.symbol
        case .health: "heart.fill"
        case .sleep: "moon.zzz.fill"
        case .rules: SettingsPane.rules.symbol
        }
    }

    var color: Color {
        switch self {
        case .history: .blue
        case .insights: .yellow
        case .charging: SettingsPane.charging.color
        case .accessories: SettingsPane.accessories.color
        case .health: .pink
        case .sleep: .purple
        case .rules: SettingsPane.rules.color
        }
    }
}

extension FeatureSet.Kit {
    var title: LocalizedStringKey {
        switch self {
        case .justTheBattery: "Just the Battery"
        case .everyday: "Everyday"
        case .everything: "Everything"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .justTheBattery: "What's left, and which apps are using it. Nothing else."
        case .everyday: "Adds history, charging and your accessories. A good place to start."
        case .everything: "Battery health, sleep and rules too, for the curious."
        }
    }
}
