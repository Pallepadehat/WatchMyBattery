import AppKit
import BatteryKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Settings › General: opening at login, the language, macOS's own battery settings, and the history.
struct GeneralPane: View {
    let model: AppModel
    @State private var language = AppLanguage.chosen

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { model.launchAtLogin.isEnabled }, set: { model.launchAtLogin.setEnabled($0) })) {
                    SettingLabel("Open at Login", symbol: "power", color: .gray) {
                        Text("Start WatchMyBattery when you log in.")
                    }
                }
                Picker(selection: $language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                } label: {
                    SettingLabel("Language", symbol: "globe", color: .blue)
                }
                .onChange(of: language) { _, language in AppLanguage.choose(language) }
                if language != AppLanguage.current {
                    LabeledContent {
                        Button("Relaunch Now") { AppLanguage.relaunch() }
                            .buttonStyle(.borderedProminent)
                    } label: {
                        Label("WatchMyBattery switches language when it opens again.", systemImage: "arrow.clockwise.circle.fill")
                            .labelStyle(InlineIconLabelStyle(color: .accentColor))
                            .font(.callout)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(.snappy, value: language)

            Section {
                LabeledContent {
                    Button("Open…") { model.openControlCenterSettings() }
                } label: {
                    SettingLabel("Hide the Built-in Battery", symbol: "rectangle.topthird.inset.filled", color: .gray) {
                        Text("Control Center › Battery › Don't Show in Menu Bar")
                    }
                }
                LabeledContent {
                    Button("Open…") { model.openBatterySettings() }
                } label: {
                    SettingLabel("Battery Settings", symbol: SettingIcon.battery, color: .green) {
                        Text("Low Power Mode, battery health and charging, in System Settings.")
                    }
                }
                if model.lowPowerMode.isSupported, model.lowPowerMode.helperState != .unavailable {
                    LowPowerModeHelperRow(lowPowerMode: model.lowPowerMode)
                }
            } header: {
                Text("macOS")
            }

            Section {
                HistoryRows(model: model)
                HistoryKeepRows(model: model)
                ClearSleepsRow(model: model)
            } header: {
                Text("History")
            } footer: {
                PaneLinkFooter("Everything the history has kept is in", link: "Stats") { model.settingsPane = .stats }
            }

            Section {
                LabeledContent {
                    Button("Show…") { model.openOnboarding() }
                } label: {
                    SettingLabel("Welcome Tour", symbol: "sparkles", color: .green) {
                        Text("The menu bar, how it moves, the panel and notifications, one step at a time.")
                    }
                }
            }

            Section {
                LabeledContent {
                    Button("Quit") { NSApp.terminate(nil) }
                } label: {
                    SettingLabel("Quit WatchMyBattery", symbol: "power", color: .red) {
                        Text("Removes the battery from the menu bar until you open the app again.")
                    }
                }
            }
        }
    }
}

// MARK: - Low Power Mode helper

/// Whether the panel's Low Power Mode switch works without a password, and a button to set that up.
private struct LowPowerModeHelperRow: View {
    let lowPowerMode: LowPowerMode

    var body: some View {
        LabeledContent {
            switch lowPowerMode.helperState {
            case .enabled:
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .labelStyle(InlineIconLabelStyle(color: .green))
            case .requiresApproval:
                Button("Allow…") { SMAppService.openSystemSettingsLoginItems() }
            case .notRegistered, .unavailable:
                Button("Set Up…") { lowPowerMode.setUpHelper() }
            }
        } label: {
            SettingLabel("Low Power Mode Without a Password", symbol: "leaf.fill", color: .yellow) {
                Text("Lets the panel switch Low Power Mode right away. macOS asks you to allow it once, in Login Items.")
            }
        }
        .onAppear { lowPowerMode.refreshHelperState() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            lowPowerMode.refreshHelperState()
        }
    }
}

// MARK: - History

/// Keeping a history on or off, and clearing it.
private struct HistoryRows: View {
    let model: AppModel
    @State private var isConfirmingClear = false

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.recordsHistory) {
            SettingLabel("Battery History", symbol: "chart.xyaxis.line", color: .green) {
                Text(
                    "The battery level and the apps that used it, hour by hour, for as long as you keep it. Apps are measured every few minutes while on battery, and the history stays on this Mac."
                )
            }
        }
        LabeledContent {
            Button("Clear…") { isConfirmingClear = true }
                .disabled(model.history.history.isEmpty)
        } label: {
            SettingLabel("Clear History", symbol: "trash.fill", color: .gray)
        }
        .confirmationDialog("Clear the battery history?", isPresented: $isConfirmingClear) {
            Button("Clear History", role: .destructive) { model.history.clear() }
        } message: {
            Text("The charts, the apps that used the most battery and what's usual for this Mac start again from now.")
        }
    }
}

/// How long the history is kept, and exporting it as CSV or JSON.
private struct HistoryKeepRows: View {
    let model: AppModel
    @State private var exportFailure: String?

    var body: some View {
        Picker(selection: Binding(get: { model.settings.historyRetention }, set: { model.setHistoryRetention($0) })) {
            ForEach(HistoryRetention.allCases) { retention in
                Text(retention.title).tag(retention)
            }
        } label: {
            SettingLabel("Keep History For", symbol: "calendar", color: .red) {
                Text("Hourly summaries, a few kilobytes a day. Insights always look at the last two weeks.")
            }
        }
        .disabled(!model.settings.recordsHistory)

        LabeledContent {
            Menu("Export…") {
                Button("Hours (CSV)…") { export(.csv) }
                Button("Apps by Day (CSV)…") { export(.appsCSV) }
                Button("Battery Vitals (CSV)…") { export(.vitalsCSV) }
                Button("Everything (JSON)…") { export(.json) }
            }
            .fixedSize()
            .disabled(model.history.history.isEmpty && model.history.profile.isEmpty)
        } label: {
            SettingLabel("Export History", symbol: "square.and.arrow.up.fill", color: .blue) {
                if let exportFailure {
                    Label(exportFailure, systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(InlineIconLabelStyle(color: .orange))
                } else {
                    Text("A row for every hour, or for every app each day, for a spreadsheet. JSON has everything, sleeps included.")
                }
            }
        }
    }

    private func export(_ format: HistoryExport.Format) {
        exportFailure = nil
        let panel = NSSavePanel()
        panel.nameFieldStringValue = HistoryExport.suggestedFileName(format)
        panel.allowedContentTypes = [format == .json ? .json : .commaSeparatedText]
        panel.canCreateDirectories = true
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try model.history.export(format, sleeps: model.sleep.log).write(to: url, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            exportFailure = error.localizedDescription
        }
    }
}

/// Clearing the sleeps, in Settings › General's History.
private struct ClearSleepsRow: View {
    let model: AppModel
    @State private var isConfirmingClear = false

    var body: some View {
        LabeledContent {
            Button("Clear…") { isConfirmingClear = true }
                .disabled(model.sleep.log.isEmpty)
        } label: {
            SettingLabel("Clear Sleeps", symbol: "moon.zzz.fill", color: .gray)
        }
        .confirmationDialog("Clear the sleeps?", isPresented: $isConfirmingClear) {
            Button("Clear Sleeps", role: .destructive) { model.sleep.clear() }
        }
    }
}
