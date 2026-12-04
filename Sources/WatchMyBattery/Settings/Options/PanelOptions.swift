import Foundation

/// What the middle of the panel's big battery shows.
enum CenterLabel: String, CaseIterable, Identifiable {
    case timeRemaining
    case percentage

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .timeRemaining: "Time remaining"
        case .percentage: "Percentage"
        }
    }
}

/// Where the AirPods card slides in.
enum AccessoryCardPosition: String, CaseIterable, Identifiable {
    /// Under the battery in the menu bar, where the panel opens.
    case belowIcon
    case topCenter
    /// In the corner, where notifications appear.
    case topRight

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .belowIcon: "Below the Menu Bar Icon"
        case .topCenter: "Top Center"
        case .topRight: "Top Right"
        }
    }
}
