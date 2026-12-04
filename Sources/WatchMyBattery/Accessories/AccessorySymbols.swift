import AppKit
import BatteryKit
import SwiftUI

/// The SF Symbols for an accessory and its parts.
///
/// Every Apple model gets its own (AirPods Pro get AirPods Pro, Beats Fit
/// Pro get Beats Fit Pro), and anything else one for its kind. Newer symbols
/// fall back to older ones on macOS versions that don't have them.
struct AccessorySymbols {
    let device: String
    let left: String
    let right: String
    let `case`: String

    func symbol(for role: Accessory.Part.Role) -> String {
        switch role {
        case .left: left
        case .right: right
        case .both, .single: device
        case .case: self.case
        }
    }

    init(_ accessory: Accessory) {
        if let family = accessory.model?.family {
            self.init(family)
            return
        }
        switch accessory.kind {
        case .earbuds:
            self.init("earbuds", Self.first("earbud.left", "earbuds"), Self.first("earbud.right", "earbuds"), "earbuds.case.fill")
        case .headphones: self.init("headphones")
        case .keyboard: self.init("keyboard.fill")
        case .mouse: self.init(Self.first("magicmouse.fill", "computermouse.fill"))
        case .trackpad: self.init("rectangle.and.hand.point.up.left.fill")
        case .gameController: self.init("gamecontroller.fill")
        case .phone: self.init("iphone")
        case .tablet: self.init("ipad")
        case .watch: self.init("applewatch")
        case .other: self.init("battery.100percent")
        }
    }

    private init(_ family: AccessoryModel.Family) {
        switch family {
        case .airPods:
            self.init("airpods", "airpod.left", "airpod.right", "airpods.chargingcase.fill")
        case .airPods3:
            self.init("airpods.gen3", "airpod.gen3.left", "airpod.gen3.right", "airpods.gen3.chargingcase.wireless.fill")
        case .airPods4:
            self.init(
                Self.first("airpods.gen4", "airpods.gen3"), Self.first("airpods.gen4.left", "airpod.gen3.left"),
                Self.first("airpods.gen4.right", "airpod.gen3.right"),
                Self.first("airpods.gen4.chargingcase.wireless.fill", "airpods.gen3.chargingcase.wireless.fill"))
        case .airPodsPro:
            self.init("airpodspro", "airpodpro.left", "airpodpro.right", "airpodspro.chargingcase.wireless.fill")
        case .airPodsMax:
            self.init("airpodsmax")
        case .powerbeats:
            self.init(
                Self.first("beats.powerbeats", "beats.earphones"), Self.first("beats.powerbeats.left", "beats.earphones"),
                Self.first("beats.powerbeats.right", "beats.earphones"))
        case .powerbeatsPro:
            self.init("beats.powerbeatspro", "beats.powerbeatspro.left", "beats.powerbeatspro.right", "beats.powerbeatspro.chargingcase.fill")
        case .fitPro:
            self.init("beats.fitpro", "beats.fitpro.left", "beats.fitpro.right", "beats.fitpro.chargingcase.fill")
        case .studioBuds:
            self.init("beats.studiobuds", "beats.studiobuds.left", "beats.studiobuds.right", "beats.studiobuds.chargingcase.fill")
        case .studioBudsPlus:
            self.init(
                Self.first("beats.studiobudsplus", "beats.studiobuds"), Self.first("beats.studiobudsplus.left", "beats.studiobuds.left"),
                Self.first("beats.studiobudsplus.right", "beats.studiobuds.right"),
                Self.first("beats.studiobudsplus.chargingcase.fill", "beats.studiobuds.chargingcase.fill"))
        case .soloBuds:
            self.init(
                Self.first("beats.solobuds", "beats.studiobuds"), Self.first("beats.solobuds.left", "beats.studiobuds.left"),
                Self.first("beats.solobuds.right", "beats.studiobuds.right"),
                Self.first("beats.solobuds.chargingcase.fill", "beats.studiobuds.chargingcase.fill"))
        case .beatsEarphones:
            self.init("beats.earphones")
        case .beatsHeadphones:
            self.init("beats.headphones")
        case .beatsPill:
            self.init(Self.first("beats.pill.fill", "hifispeaker.fill"))
        case .magicMouse:
            self.init(Self.first("magicmouse.fill", "computermouse.fill"))
        case .magicKeyboard:
            self.init("keyboard.fill")
        case .magicTrackpad:
            self.init("rectangle.and.hand.point.up.left.fill")
        }
    }

    private init(_ device: String, _ left: String? = nil, _ right: String? = nil, _ case: String? = nil) {
        self.device = device
        self.left = left ?? device
        self.right = right ?? device
        self.case = `case` ?? device
    }

    /// The first symbol this macOS has. Remembered, as finding out loads the symbol, and the rows ask again every time
    /// they redraw.
    private static func first(_ names: String...) -> String {
        if let name = firstAvailable[names] { return name }
        let name = names.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? names.last!
        firstAvailable[names] = name
        return name
    }

    private static var firstAvailable: [[String]: String] = [:]
}

extension Accessory {
    var symbols: AccessorySymbols { AccessorySymbols(self) }
}

extension Accessory.Part {
    /// At or below this, a level shows in red, like the iPhone's battery widget.
    static let lowPercentage = 20

    var isLow: Bool { percentage <= Self.lowPercentage && !isCharging }

    /// "Left", "Right", "Case"; nothing for an accessory's only battery.
    var title: LocalizedStringKey? {
        switch role {
        case .left: "Left"
        case .right: "Right"
        case .both: "Earbuds"
        case .case: "Case"
        case .single: nil
        }
    }

    /// For VoiceOver and notifications: "Left 80%", or just "80%".
    var spokenDescription: String {
        let level = level.formatted(.percent.precision(.fractionLength(0)))
        let charging = isCharging ? String(localized: ", charging") : ""
        switch role {
        case .left: return String(localized: "Left \(level)") + charging
        case .right: return String(localized: "Right \(level)") + charging
        case .both: return String(localized: "Earbuds \(level)") + charging
        case .case: return String(localized: "Case \(level)") + charging
        case .single: return level + charging
        }
    }
}
