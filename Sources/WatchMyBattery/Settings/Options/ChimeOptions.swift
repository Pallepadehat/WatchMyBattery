import BatteryKit
import Foundation

/// When the charging chime plays.
enum ChimeMoments: String, CaseIterable, Identifiable {
    case pluggingInAndUnplugging
    /// Most MacBooks already chime when you plug in.
    case unpluggingOnly

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .pluggingInAndUnplugging: "Plugging In and Unplugging"
        case .unpluggingOnly: "Unplugging Only"
        }
    }

    func includes(_ change: PowerChange) -> Bool {
        self == .pluggingInAndUnplugging || change == .unplugged
    }
}

/// The sound the charging chime makes.
enum ChimeSound: String, CaseIterable, Identifiable {
    /// WatchMyBattery's own: two notes, rising as you plug in and falling as you unplug (see ``ChimeSynth``).
    case watchMyBattery
    case glass = "Glass"
    case pop = "Pop"
    case purr = "Purr"
    case tink = "Tink"
    case bottle = "Bottle"

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .watchMyBattery: "WatchMyBattery"
        case .glass: "Glass"
        case .pop: "Pop"
        case .purr: "Purr"
        case .tink: "Tink"
        case .bottle: "Bottle"
        }
    }
}
