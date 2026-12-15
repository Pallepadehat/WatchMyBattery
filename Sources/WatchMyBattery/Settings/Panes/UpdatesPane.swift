import SwiftUI

/// The Updates pane: Check Now, how WatchMyBattery keeps itself up to date, and whether it says what's new after.
struct UpdatesPane: View {
    let model: AppModel

    var body: some View {
        Form {
            Section {
                UpdateRows(updater: model.updater)
            }
            Section {
                WhatsNewRows(model: model)
            }
            Section {
                SupportCard()
            }
        }
    }
}

private struct UpdateRows: View {
    @Bindable var updater: Updater

    var body: some View {
        UpdateCheckRow(updater: updater)
        Toggle(isOn: $updater.checksAutomatically) {
            SettingLabel("Check for Updates Automatically", symbol: "arrow.triangle.2.circlepath", color: .blue)
        }
        Picker(selection: $updater.checkInterval) {
            ForEach(Updater.CheckInterval.allCases) { interval in
                Text(interval.title).tag(interval)
            }
        } label: {
            SettingLabel("Check", symbol: "clock.fill", color: .blue)
        }
        .disabled(!updater.checksAutomatically)
        Toggle(isOn: $updater.downloadsAutomatically) {
            SettingLabel("Install Updates Automatically", symbol: "square.and.arrow.down.fill", color: .blue)
        }
        .disabled(!updater.checksAutomatically)
    }
}

/// What's New: whether its card opens by itself after an update, and a way to it any time, for whoever keeps it off or
/// closed it too soon.
private struct WhatsNewRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.showsWhatsNew) {
            SettingLabel("Show What's New After Updating", symbol: "gift.fill", color: .pink) {
                Group {
                    if settings.showsWhatsNew {
                        Text("A card with what's new, once, when an update brings something to turn on.")
                    } else {
                        Text("Updates come quietly. What's new is always here.")
                    }
                }
                .contentTransition(.opacity)
            }
        }
        .animation(.snappy, value: settings.showsWhatsNew)
        if let newest = ReleaseNotes.all.first {
            LabeledContent {
                Button("Open") { model.openWhatsNew() }
                    .accessibilityLabel("Open What's New")
            } label: {
                SettingLabel("What's New in \(newest.version.displayName)", symbol: "sparkles", color: .purple) {
                    Text(newest.headline)
                }
            }
        }
    }
}

/// "Check Now", with the answer right in the row: checking, up to date, a new version, or what went wrong.
private struct UpdateCheckRow: View {
    let updater: Updater

    var body: some View {
        LabeledContent {
            switch updater.checkState {
            case .checking:
                ProgressView().controlSize(.small)
            case .available:
                Button("Install…") { updater.installUpdate() }
                    .buttonStyle(.borderedProminent)
            default:
                Button("Check Now") { updater.checkNow() }
                    .disabled(!updater.canCheckForUpdates)
            }
        } label: {
            SettingLabel("Updates", symbol: "sparkles", color: .indigo) {
                status
                    .contentTransition(.opacity)
            }
        }
        .animation(.snappy, value: updater.checkState)
    }

    @ViewBuilder private var status: some View {
        switch updater.checkState {
        case .checking:
            Text("Checking for updates…")
        case .upToDate:
            Label("WatchMyBattery \(updater.currentVersion) is the latest version.", systemImage: "checkmark.circle.fill")
                .labelStyle(InlineIconLabelStyle(color: .green))
        case .available(let version):
            Label("Version \(version) is available.", systemImage: "arrow.down.circle.fill")
                .labelStyle(InlineIconLabelStyle(color: .accentColor))
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .labelStyle(InlineIconLabelStyle(color: .orange))
                .lineLimit(2)
        case .idle:
            if let lastCheck = updater.lastCheck {
                Text("Version \(updater.currentVersion) · Last checked \(lastCheck, format: .relative(presentation: .named))")
            } else {
                Text("Version \(updater.currentVersion)")
            }
        }
    }
}
