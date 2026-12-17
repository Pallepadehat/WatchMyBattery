import AppKit
import BatteryKit
import ServiceManagement
import SwiftUI

/// Stats › Background: what uses the battery without being seen. The helpers and launch agents that run by themselves,
/// with the app that installed each, and how often each program wakes the processor.
struct BackgroundStats: View {
    let model: AppModel
    @State private var report: HiddenDrainReport?
    @State private var showsAllHelpers = false
    @State private var showsAllWakeups = false

    /// How far back this tab and Sleep's figures go.
    static let days = 7
    private static let limit = 8

    var body: some View {
        let report = report ?? model.history.hiddenDrain.log.report(days: Self.days)
        Form {
            if !model.settings.recordsHistory {
                HistoryOffSection(model: model)
            } else if report.helpers.isEmpty, report.byWakeups.isEmpty {
                Section {
                    StatsEmptyState(
                        symbol: "gearshape.2.fill", color: .teal, title: "Nothing Measured Yet",
                        message: "After a while on battery, this shows the helpers that run by themselves, and what keeps waking the processor.")
                }
            } else {
                helpers(report.helpers)
                wakeups(report.byWakeups)
            }
        }
        .task(id: model.history.hiddenDrain.revision) { self.report = model.history.hiddenDrain.log.report(days: Self.days) }
    }

    // MARK: - Helpers

    private func helpers(_ programs: [HiddenDrainLog.Program]) -> some View {
        Section {
            if programs.isEmpty {
                Label("No helpers used your battery.", systemImage: "checkmark.circle.fill")
                    .labelStyle(InlineIconLabelStyle(color: .green))
            }
            let most = programs.first?.joules ?? 1
            ForEach(showsAllHelpers ? programs[...] : programs.prefix(Self.limit), id: \.key) { program in
                let installer = program.origin?.appBundleIdentifier
                let look = AppLook.of(.init(name: program.name, bundleIdentifier: installer))
                IconBarRow(
                    icon: look.icon, tint: look.tint, name: program.name, caption: HelperText.caption(program), fraction: program.joules / max(most, 0.001)
                ) {
                    if let use = HistoryText.batteryUse(joules: program.joules, rate: model.history.pointsPerJoule) {
                        Text("\(Text(use).foregroundStyle(.primary).fontWeight(.medium)) of battery")
                    } else {
                        Text(HistoryText.watts(program.watts))
                    }
                }
                .help(HelperText.help(program))
                .contextMenu {
                    if let path = program.path {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)]) }
                    }
                }
            }
            ShowMoreButton(total: programs.count, limit: Self.limit, showsAll: $showsAllHelpers)
            LabeledContent {
                Button("Open…") { SMAppService.openSystemSettingsLoginItems() }
            } label: {
                SettingLabel("Login Items", symbol: "list.bullet", color: .gray) {
                    Text("Turn off the ones you don't need in System Settings › General › Login Items.")
                }
            }
        } header: {
            Text("Helpers and Launch Agents")
        } footer: {
            StatsFootnote("Programs that run by themselves, on battery over the last 7 days. What an app starts for itself while it's open counts as the app.")
        }
    }

    // MARK: - Wakeups

    @ViewBuilder private func wakeups(_ programs: [HiddenDrainLog.Program]) -> some View {
        if let most = programs.first?.wakeupsPerSecond {
            Section {
                ForEach(showsAllWakeups ? programs[...] : programs.prefix(Self.limit), id: \.key) { program in
                    let look = AppLook.of(.init(name: program.name, bundleIdentifier: program.bundleIdentifier ?? program.origin?.appBundleIdentifier))
                    let rate = program.wakeupsPerSecond ?? 0
                    IconBarRow(
                        icon: look.icon, tint: look.tint, name: program.name,
                        caption: program.isRestless ? String(localized: "Wakes it all the time while doing little") : nil, isWarning: program.isRestless,
                        fraction: rate / max(most, 0.001)
                    ) {
                        Text(
                            "\(Text(rate.formatted(.number.precision(.fractionLength(rate < 10 ? 1 : 0)))).foregroundStyle(.primary).fontWeight(.medium)) a second"
                        )
                    }
                    .help("Drew \(HistoryText.watts(program.watts)) on average, over \(HistoryText.duration(program.seconds)).")
                }
                ShowMoreButton(total: programs.count, limit: Self.limit, showsAll: $showsAllWakeups)
            } header: {
                Text("Processor Wakeups")
            } footer: {
                StatsFootnote(
                    "The processor saves power by resting between tasks. A program that wakes it often keeps it from that, even when it does next to nothing. On average while running, on battery over the last 7 days."
                )
            }
        }
    }
}

/// "Show All 23" and back, when there are more rows than fit a glance.
private struct ShowMoreButton: View {
    let total: Int
    let limit: Int
    @Binding var showsAll: Bool

    var body: some View {
        if total > limit {
            Button {
                withAnimation(.snappy(duration: 0.3)) { showsAll.toggle() }
            } label: {
                if showsAll { Text("Show Fewer") } else { Text("Show All \(total)") }
            }
            .buttonStyle(.link)
        }
    }
}

enum HelperText {
    /// "Installed by Google Chrome · Launch agent", or just what starts it when nothing says who did.
    static func caption(_ program: HiddenDrainLog.Program) -> String? {
        guard let origin = program.origin else { return nil }
        let kind: String =
            switch origin.kind {
            case .launchAgent: String(localized: "Launch agent")
            case .launchDaemon: String(localized: "Launch daemon")
            case .appHelper: String(localized: "App helper")
            case .program: String(localized: "Background program")
            }
        guard let app = origin.appName else { return kind }
        return String(localized: "Installed by \(app) · \(kind)")
    }

    /// Where it is and what launchd calls it, for looking it up.
    static func help(_ program: HiddenDrainLog.Program) -> String {
        [program.origin?.label, program.path].compactMap(\.self).joined(separator: "\n")
    }
}
