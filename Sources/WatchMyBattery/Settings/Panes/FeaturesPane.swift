import BatteryKit
import SwiftUI

/// Settings › Features: what WatchMyBattery does beyond the battery itself, each with a switch that takes it out of the
/// panel, the sidebar and Stats altogether.
struct FeaturesPane: View {
    let model: AppModel

    var body: some View {
        let settings = model.settings
        Form {
            Section {
                Picker(selection: kit) {
                    ForEach(FeatureSet.Kit.allCases) { kit in
                        Text(kit.title).tag(FeatureSet.Kit?.some(kit))
                    }
                } label: {
                    Text("Start From")
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("The battery, the apps using it and the time left are always there.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(AppFeature.allCases) { feature in
                    Toggle(isOn: settings.binding(for: feature)) {
                        SettingLabel(feature.title, symbol: feature.symbol, color: feature.color) {
                            Text(feature.detail)
                        }
                    }
                }
            } footer: {
                Text("What you turn off leaves the panel, Stats and this sidebar, and work only it needs stops. What it has recorded stays on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var kit: Binding<FeatureSet.Kit?> {
        Binding(
            get: { model.settings.features.kit },
            set: { kit in
                guard let kit else { return }
                withAnimation(.snappy) { model.settings.apply(kit) }
            })
    }
}

extension AppSettings {
    /// A feature's switch.
    func binding(for feature: AppFeature) -> Binding<Bool> {
        Binding(get: { self.isOn(feature) }, set: { on in withAnimation(.snappy) { self.setFeature(feature, on) } })
    }
}
