import Foundation

/// A part of WatchMyBattery that can be left out altogether: off, it's gone from the panel, Settings and Stats, and the
/// work only it needs isn't done. The battery, its apps and the time left are always there, as they are the app.
///
/// The raw values are what's saved, so they stay as they are; the order of the cases is the order they're listed in.
public enum AppFeature: String, CaseIterable, Sendable, Identifiable {
    case history
    case insights
    case charging
    case accessories
    case health
    /// The sleeps, and what goes on in the background.
    case sleep
    case rules

    public var id: Self { self }

    /// What it can't do without: insights are worked out from the history.
    public var requirement: AppFeature? {
        switch self {
        case .insights: .history
        case .history, .charging, .accessories, .health, .sleep, .rules: nil
        }
    }

    /// Its parts of the panel, which can still be hidden one by one while it's on (``PanelLayout``).
    public var panelItems: Set<PanelItem> {
        switch self {
        case .history: [.history]
        case .insights: [.insights]
        case .charging: [.chargeLimit]
        case .accessories: [.accessories]
        case .health: [.health, .temperature, .voltage]
        case .sleep: [.sleep]
        case .rules: []
        }
    }
}

/// Which features are on. Only the ones turned off are kept, so a feature that's new in an update starts on.
public struct FeatureSet: Sendable, Equatable {
    /// Turned off by hand. One that's not in here can still be off, for want of its requirement.
    public private(set) var off: Set<AppFeature>

    public static let everything = FeatureSet(off: [])

    public init(off: Set<AppFeature>) {
        self.off = off
    }

    /// From what was saved. Names this version doesn't know are left out.
    public init(savedOff: [String]) {
        off = Set(savedOff.compactMap(AppFeature.init))
    }

    public var savedOff: [String] { AppFeature.allCases.filter(off.contains).map(\.rawValue) }

    public func isOn(_ feature: AppFeature) -> Bool {
        !off.contains(feature) && feature.requirement.map(isOn) ?? true
    }

    /// The features that are on, in order.
    public var on: [AppFeature] { AppFeature.allCases.filter(isOn) }

    /// Turning one on turns on what it needs. Turning one off leaves what needs it to come back along with it.
    public mutating func set(_ feature: AppFeature, _ isOn: Bool) {
        guard isOn else {
            off.insert(feature)
            return
        }
        off.remove(feature)
        if let requirement = feature.requirement { set(requirement, true) }
    }

    /// The parts of the panel that belong to features that are off.
    public var hiddenPanelItems: Set<PanelItem> {
        AppFeature.allCases.filter { !isOn($0) }.reduce(into: []) { $0.formUnion($1.panelItems) }
    }

    // MARK: - Kits

    /// A starting point, chosen in one go.
    public enum Kit: String, CaseIterable, Sendable, Identifiable {
        case justTheBattery
        case everyday
        case everything

        public var id: Self { self }

        public var features: FeatureSet {
            switch self {
            case .justTheBattery: FeatureSet(off: Set(AppFeature.allCases))
            case .everyday: FeatureSet(off: [.health, .sleep, .rules])
            case .everything: .everything
            }
        }
    }

    /// The kit this comes down to; `nil` for a choice of one's own.
    public var kit: Kit? { Kit.allCases.first { $0.features.on == on } }
}
