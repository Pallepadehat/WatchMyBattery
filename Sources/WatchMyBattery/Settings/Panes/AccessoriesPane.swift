import AppKit
import BatteryKit
import SwiftUI

/// Settings › Accessories: what's connected, the AirPods card, and iPhones and iPads.
struct AccessoriesPane: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        let accessories = model.accessories.accessories
        Form {
            Section {
                if accessories.isEmpty {
                    Text("No accessories with a battery are connected.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(accessories) { accessory in
                        AccessoryRow(accessory: accessory, monitor: model.accessories)
                    }
                }
            } header: {
                Text("Connected")
            } footer: {
                Text("AirPods, Beats and other headphones, the Magic Mouse, Keyboard and Trackpad, game controllers, and your iPhone and iPad.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(isOn: $settings.showsAccessoryCard) {
                    SettingLabel("AirPods Card", symbol: "airpodspro", color: .cyan) {
                        Text("Slides in below the menu bar when AirPods or other headphones connect, with the battery of each earbud and the case.")
                    }
                }
                if settings.showsAccessoryCard {
                    Picker("Position", selection: $settings.accessoryCardPosition) {
                        ForEach(AccessoryCardPosition.allCases) { position in
                            Text(position.title).tag(position)
                        }
                    }
                    .indentedUnderSetting()
                    Picker("Stays For", selection: $settings.accessoryCardDuration) {
                        ForEach(AppSettings.accessoryCardDurations, id: \.self) { seconds in
                            Text(Duration.seconds(seconds), format: .units(allowed: [.seconds], width: .wide)).tag(seconds)
                        }
                    }
                    .indentedUnderSetting()
                    LabeledContent {
                        Button("Show Card") { model.showAccessoryCard(previewHeadphones) }
                    } label: {
                        Text("Stays while the pointer is over it. Click it to open the panel.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .indentedUnderSetting()
                }
            } header: {
                Text("When Headphones Connect")
            }
            .animation(.snappy, value: settings.showsAccessoryCard)

            Section {
                Toggle(isOn: $settings.showsAccessories) {
                    SettingLabel("Accessories in the Panel", symbol: "list.bullet", color: .gray) {
                        Text("Under the battery, each with the level of every part.")
                    }
                }
                Toggle(isOn: Binding(get: { settings.showsDevices }, set: { model.setShowsDevices($0) })) {
                    SettingLabel("iPhone and iPad", symbol: "iphone", color: .blue) {
                        Text("Their battery, next to your accessories.")
                    }
                }
                // Until one shows up, how to get it there.
                if settings.showsDevices, !accessories.contains(where: { $0.kind == .phone || $0.kind == .tablet }) {
                    DeviceSetupSteps()
                }
            } footer: {
                Text("An Apple Watch only talks to its iPhone, so a Mac can't read its battery.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The headphones that are connected, or a pair of AirPods Pro to show what the card looks like.
    private var previewHeadphones: Accessory {
        model.accessories.accessories.first { $0.kind.isAudio }
            ?? Accessory(
                id: "preview", name: "AirPods Pro", kind: .earbuds,
                parts: [.init(role: .left, percentage: 84), .init(role: .right, percentage: 84), .init(role: .case, percentage: 61, isCharging: true)],
                productID: 0x2027, vendorID: 0x004C)
    }
}

/// How to get an iPhone or iPad to show up, once over a cable and then over Wi‑Fi for good. Folded away until asked
/// for.
private struct DeviceSetupSteps: View {
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 14) {
                step(
                    "cable.connector", color: .gray, title: "Connect it once",
                    detail: "Plug it into this Mac with a cable, unlock it, and tap Trust.")
                step(
                    "macwindow", color: .blue, title: "Turn on Wi‑Fi in Finder",
                    detail: "Select it in Finder's sidebar. On the General tab, turn on “Show this iPhone when on Wi‑Fi” and click Apply.")
                step(
                    "wifi", color: .green, title: "Unplug it",
                    detail: "It now shows up whenever it's on the same Wi‑Fi as this Mac and awake.")
                Button("Open Finder") {
                    NSWorkspace.shared.open(URL(filePath: "/System/Library/CoreServices/Finder.app"))
                }
                .indentedUnderSetting()
            }
            .padding(.top, 10)
            .padding(.bottom, 4)
        } label: {
            Text("How to Show Your iPhone or iPad")
                .foregroundStyle(.secondary)
        }
    }

    private func step(_ symbol: String, color: Color, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            SettingIcon(symbol: symbol, color: color, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
