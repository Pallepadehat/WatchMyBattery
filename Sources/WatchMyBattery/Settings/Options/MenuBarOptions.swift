import BatteryKit
import Foundation

/// How the battery looks in the menu bar.
enum MenuBarIconStyle: String, CaseIterable, Identifiable {
    /// A battery, like macOS's own.
    case battery
    /// A ring that fills as it charges.
    case ring
    /// No icon: only the text beside it.
    case textOnly

    var id: Self { self }

    /// The text shown with this style: text only always has some, the percentage unless something else was chosen.
    func shownLabel(_ chosen: MenuBarLabel) -> MenuBarLabel {
        self == .textOnly && chosen == .none ? .percentage : chosen
    }

    var title: LocalizedStringResource {
        switch self {
        case .battery: "Battery"
        case .ring: "Ring"
        case .textOnly: "Text Only"
        }
    }
}

extension MenuBarLabel {
    var title: LocalizedStringResource {
        switch self {
        case .none: "Nothing"
        case .percentage: "Percentage"
        case .timeRemaining: "Time Left"
        case .powerDraw: "Power Draw"
        }
    }
}

/// A style of one of the menu bar's motions, as Settings lists it.
protocol MotionStyle: Hashable, Identifiable, CaseIterable where AllCases: RandomAccessCollection {
    var title: LocalizedStringResource { get }
}

extension ChargingMotionStyle: MotionStyle {
    var title: LocalizedStringResource {
        switch self {
        case .flow: "Flow"
        case .liquid: "Liquid"
        case .stripes: "Stripes"
        }
    }
}

extension TrickleMotionStyle: MotionStyle {
    var title: LocalizedStringResource {
        switch self {
        case .calmLiquid: "Calm Liquid"
        case .slowPulse: "Slow Pulse"
        }
    }
}

extension HoldingMotionStyle: MotionStyle {
    var title: LocalizedStringResource {
        switch self {
        case .stillWater: "Still Water"
        case .heartbeat: "Heartbeat"
        case .breathing: "Breathing"
        }
    }
}
