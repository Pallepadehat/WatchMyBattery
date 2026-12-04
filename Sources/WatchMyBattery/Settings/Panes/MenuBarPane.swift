import BatteryKit
import SwiftUI

/// Settings › Menu Bar: the icon's style and text, how it moves, and the panel's keyboard shortcut.
struct MenuBarPane: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                MenuBarStylePicker(snapshot: model.battery.snapshot, settings: settings, watts: model.powerDraw.watts)
                    .listRowInsets(EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
                // Shows what the menu bar shows (text only turns "Nothing" into the percentage), and saves what you pick.
                Picker(selection: Binding(get: { settings.effectiveMenuBarLabel }, set: { settings.menuBarLabel = $0 })) {
                    ForEach(MenuBarLabel.allCases) { label in
                        // Text only always shows some text, so "Nothing" isn't a choice there.
                        if label != .none || settings.menuBarIconStyle != .textOnly {
                            Text(label.title).tag(label)
                        }
                    }
                } label: {
                    SettingLabel(settings.menuBarIconStyle == .textOnly ? "Text" : "Beside the Icon", symbol: "textformat", color: .blue) {
                        Text(labelSubtitle(settings.effectiveMenuBarLabel))
                    }
                }
                if settings.menuBarIconStyle == .battery {
                    Toggle(isOn: $settings.showsPercentageInside) {
                        SettingLabel("Percentage Inside the Battery", symbol: SettingIcon.batteryWithNumber, color: .green) {
                            Text("Printed in the battery, cut out of the charge so it reads on any wallpaper.")
                        }
                    }
                    .transition(.opacity)
                }
            } header: {
                Text("Style")
            }
            .animation(.snappy, value: settings.menuBarIconStyle)
            Section {
                Toggle(isOn: $settings.usesColor) {
                    SettingLabel("Colorful States", symbol: "paintpalette.fill", color: .orange) {
                        Text("Green while charging, yellow in Low Power Mode, red when low.")
                    }
                }
                Toggle(isOn: $settings.showsChargingAnimation) {
                    SettingLabel("Charging Animation", symbol: "bolt.fill", color: .green) {
                        Text("The battery moves while it charges and while it's held, here and in the panel.")
                    }
                }
                if settings.showsChargingAnimation {
                    MotionPicker("While Charging", symbol: "bolt.fill", selection: $settings.chargingMotion) {
                        switch $0 {
                        case .flow: "A soft swell of light rolls into the battery."
                        case .liquid: "The charge ripples like a liquid as it rises. Moves all the time."
                        case .stripes: "Stripes glide through the part still to charge."
                        }
                    }
                    MotionPicker("Last Few Percent", symbol: "battery.100percent.bolt", selection: $settings.trickleMotion) {
                        switch $0 {
                        case .calmLiquid: "The liquid slows to a gentle sway. Moves all the time."
                        case .slowPulse: "The edge of the charge pulses softly."
                        }
                    }
                    MotionPicker("Holding the Charge", symbol: "powerplug.fill", selection: $settings.holdingMotion) {
                        switch $0 {
                        case .stillWater: "The liquid at rest, tilting very slowly. Moves all the time."
                        case .heartbeat: "The plug gives a soft double beat every few seconds."
                        case .breathing: "The charge dims a little and comes back, slowly."
                        }
                    }
                }
            } header: {
                Text("Look")
            }
            .animation(.snappy, value: settings.showsChargingAnimation)
            Section {
                LabeledContent {
                    ShortcutRecorder(model: model)
                } label: {
                    SettingLabel("Keyboard Shortcut", symbol: "command", color: .gray) {
                        if model.isPanelShortcutTaken {
                            Label("Another app uses this shortcut. Choose a different one.", systemImage: "exclamationmark.triangle.fill")
                                .labelStyle(InlineIconLabelStyle(color: .orange))
                        } else {
                            Text("Opens and closes the panel from any app.")
                        }
                    }
                }
            } header: {
                Text("Panel")
            }
        }
    }

    private func labelSubtitle(_ label: MenuBarLabel) -> LocalizedStringKey {
        switch label {
        case .none: "Just the icon."
        case .percentage: "How charged the battery is."
        case .timeRemaining: "Until empty, or until full while charging. The percentage when there's no time to show."
        case .powerDraw: "What the whole Mac draws right now, read every few seconds while it's shown."
        }
    }
}

/// One state's animation: a menu of its styles, with what the chosen one does underneath.
private struct MotionPicker<Style: MotionStyle>: View {
    let title: LocalizedStringKey
    let symbol: String
    @Binding var selection: Style
    let describe: (Style) -> LocalizedStringKey

    init(_ title: LocalizedStringKey, symbol: String, selection: Binding<Style>, describe: @escaping (Style) -> LocalizedStringKey) {
        self.title = title
        self.symbol = symbol
        _selection = selection
        self.describe = describe
    }

    var body: some View {
        Picker(selection: $selection) {
            ForEach(Style.allCases) { style in
                Text(style.title).tag(style)
            }
        } label: {
            SettingLabel(title, symbol: symbol, color: .green) {
                Text(describe(selection))
            }
        }
        .padding(.leading, 12)
        .transition(.opacity)
    }
}
