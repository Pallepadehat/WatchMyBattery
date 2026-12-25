import AppKit
import BatteryKit
import SwiftUI

/// Settings › Panel: what the panel shows, and the apps it leaves out.
struct PanelPane: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                LabeledContent {
                    Button("Edit…") { model.editPanel() }
                        .disabled(!model.battery.snapshot.hasBattery)
                } label: {
                    SettingLabel("Edit Panel", symbol: "slider.horizontal.3", color: .blue) {
                        Text("Drag its parts into the order you like, and hide the ones you don't need.")
                    }
                }
            }
            Section {
                Picker(selection: $settings.centerLabel) {
                    ForEach(CenterLabel.allCases) { label in
                        Text(label.title).tag(label)
                    }
                } label: {
                    SettingLabel("Inside the Battery", symbol: SettingIcon.batteryWithNumber, color: .green)
                }
                Picker(selection: $settings.maximumApps) {
                    ForEach(AppSettings.appCountRange, id: \.self) { count in
                        Text(count.formatted()).tag(count)
                    }
                } label: {
                    SettingLabel("Apps Shown", symbol: "square.stack.3d.up.fill", color: .purple) {
                        Text("The apps using the most energy each get a slice.")
                    }
                }
                Toggle(isOn: $settings.showsSystemSlice) {
                    SettingLabel("Display & System", symbol: "sun.max.fill", color: .gray) {
                        Text("A slice for the power no app accounts for: the screen, graphics, Wi‑Fi, Bluetooth and macOS itself.")
                    }
                }
                if settings.isOn(.health) {
                    Toggle(isOn: $settings.showsBatteryReadings) {
                        SettingLabel("Temperature, Voltage and Current", symbol: "thermometer.medium", color: .orange) {
                            Text("What the battery controller measures, under the battery.")
                        }
                    }
                }
            } header: {
                Text("Battery")
            }
            Section {
                Toggle(isOn: $settings.confirmsQuit) {
                    SettingLabel("Ask Before Quitting", symbol: "hand.raised.fill", color: .red) {
                        Text("When you drag an app out of the battery. Delete on a selected slice always asks.")
                    }
                }
                HiddenAppsRow(model: model)
            } header: {
                Text("Apps")
            } footer: {
                Text("Tip: press Tab to move between slices with the keyboard, and Delete to quit one.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                if settings.isOn(.insights) {
                    Toggle(isOn: $settings.showsInsights) {
                        SettingLabel("Insights", symbol: "lightbulb.fill", color: .yellow) {
                            Text("A line in the panel when the Mac uses more power than usual, or a new app uses a lot.")
                        }
                    }
                }
                if settings.isOn(.history) {
                    Toggle(isOn: $settings.showsForecast) {
                        SettingLabel("Forecast", symbol: "chart.line.downtrend.xyaxis", color: .teal) {
                            Text("On battery, the last 24 hours' chart goes on past now with where the level is headed, and when it should reach 20%.")
                        }
                    }
                }
                Toggle(isOn: $settings.usesOwnTimeEstimates) {
                    SettingLabel("Smarter Time Left", symbol: "clock.fill", color: .indigo) {
                        Text(
                            "The time left from the pace now, how your battery usually goes at this hour and with the apps you have open, as a range when it can't be sure; and the time to full from how your battery slows down as it fills. Off, it's macOS's own time, from the last few minutes."
                        )
                    }
                }
                if settings.isOn(.sleep) {
                    Toggle(isOn: $settings.showsSleep) {
                        SettingLabel("Sleep", symbol: "moon.zzz.fill", color: .purple) {
                            Text("The last sleep and how much it used, and what's keeping the Mac awake.")
                        }
                    }
                }
            } header: {
                Text(settings.isOn(.insights) ? "Insights" : "Time Left")
            } footer: {
                if settings.features == .everything {
                    PaneLinkFooter("The whole history, charging and battery health are in", link: "Stats") { model.settingsPane = .stats }
                } else {
                    PaneLinkFooter("Whole parts of the panel can be turned off in", link: "Features") { model.settingsPane = .features }
                }
            }
        }
    }
}

// MARK: - Hidden apps

/// Apps that never get a slice of the battery, with buttons to add and remove them.
private struct HiddenAppsRow: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent {
                Button("Add…", action: add)
            } label: {
                SettingLabel("Hidden Apps", symbol: "eye.slash.fill", color: .gray) {
                    Text("Never shown in the battery, so they can't be quit by accident.")
                }
            }
            if !model.settings.excludedApps.isEmpty {
                VStack(spacing: 0) {
                    ForEach(model.settings.excludedApps, id: \.self) { bundleIdentifier in
                        HiddenAppItem(bundleIdentifier: bundleIdentifier) {
                            withAnimation(.snappy) { model.removeExclusion(bundleIdentifier) }
                        }
                    }
                }
                .indentedUnderSetting()
            }
        }
    }

    private func add() {
        let chosen = InstalledApp.choose(
            prompt: String(localized: "Hide"), message: String(localized: "Choose apps that should never get a slice of the battery."))
        guard !chosen.isEmpty else { return }
        withAnimation(.snappy) {
            for bundleIdentifier in chosen { model.settings.exclude(bundleIdentifier: bundleIdentifier) }
            model.usage.excludedApps = Set(model.settings.excludedApps)
        }
    }
}

private struct HiddenAppItem: View {
    let bundleIdentifier: String
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let icon = InstalledApp.icon(of: bundleIdentifier) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "app.dashed")
                    .frame(width: 20, height: 20)
                    .foregroundStyle(.secondary)
            }
            Text(InstalledApp.name(of: bundleIdentifier))
                .lineLimit(1)
            Spacer()
            Button(action: remove) {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Show in the battery again")
            .accessibilityLabel("Show in the battery again")
        }
        .padding(.vertical, 3)
        .transition(.opacity)
    }
}
