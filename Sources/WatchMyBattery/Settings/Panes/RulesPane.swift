import AppKit
import BatteryKit
import SwiftUI

/// Settings › Rules: what to do by itself when the battery drops to a level, charges to one, or the charger is
/// connected or disconnected. Turn on Low Power Mode, quit apps, change the charge limit, run a shortcut.
struct RulesPane: View {
    /// The pane's colour in the sidebar, and the empty list's icon.
    static let color = Color(red: 1, green: 0.42, blue: 0.2)

    let model: AppModel
    /// The rule open in the editor: a copy, saved on Done.
    @State private var editing: BatteryRule?
    @State private var isNew = false

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                if settings.rules.isEmpty {
                    EmptyRules { suggestion in
                        settings.rules.append(BatteryRule(trigger: suggestion.trigger, actions: suggestion.actions))
                    }
                } else {
                    ForEach($settings.rules) { $rule in
                        RuleRow(rule: $rule, runner: model.rules) {
                            isNew = false
                            editing = rule
                        } delete: {
                            settings.rules.removeAll { $0.id == rule.id }
                        }
                    }
                }
            } header: {
                Text("Rules")
            } footer: {
                HStack {
                    Text("Rules work automatically whenever WatchMyBattery is running.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Add Rule…") {
                        isNew = true
                        editing = BatteryRule(trigger: .dropsTo(20), actions: [.lowPowerMode(true)])
                    }
                }
            }

            if usesLowPowerMode, model.lowPowerMode.helperState != .enabled, model.lowPowerMode.isSupported {
                Section {
                    HelperNote(lowPowerMode: model.lowPowerMode)
                }
            }

            Section {
                ShortcutsTips()
            } header: {
                Text("Shortcuts")
            }
        }
        .sheet(item: $editing) { rule in
            RuleEditor(rule: rule, isNew: isNew, model: model) { saved in
                if let index = settings.rules.firstIndex(where: { $0.id == saved.id }) {
                    settings.rules[index] = saved
                } else {
                    settings.rules.append(saved)
                }
                editing = nil
            } delete: {
                settings.rules.removeAll { $0.id == rule.id }
                editing = nil
            } cancel: {
                editing = nil
            }
        }
        .task { model.lowPowerMode.refreshHelperState() }
    }

    private var usesLowPowerMode: Bool {
        model.settings.rules.contains { rule in
            rule.isEnabled && rule.actions.contains { if case .lowPowerMode = $0 { true } else { false } }
        }
    }
}

// MARK: - The list

/// One rule: its trigger, what it does, when it last ran, and a switch.
private struct RuleRow: View {
    @Binding var rule: BatteryRule
    let runner: RuleRunner
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            SettingIcon(symbol: RuleText.triggerSymbol(rule.trigger), color: color, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(RuleText.trigger(rule.trigger))
                Text(rule.actions.isEmpty ? String(localized: "Does nothing yet") : rule.actions.map(RuleText.action).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let problem = runner.problems[rule.id] {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(InlineIconLabelStyle(color: .orange))
                        .font(.caption)
                } else if let ran = runner.lastRun[rule.id] {
                    Text("Ran at \(ran.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            Button("Edit…", action: edit)
                .controlSize(.small)
            Toggle("On", isOn: $rule.isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .opacity(rule.isEnabled ? 1 : 0.6)
        .contentShape(.rect)
        .onTapGesture(count: 2, perform: edit)
        .contextMenu {
            Button("Edit…", action: edit)
            Button("Run Now") { runner.run(rule) }
            Divider()
            Button("Delete", role: .destructive, action: delete)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Run Now") { runner.run(rule) }
    }

    private var color: Color {
        switch rule.trigger {
        case .dropsTo: .orange
        case .chargesTo, .pluggedIn: Color(red: 0.2, green: 0.74, blue: 0.35)
        case .unplugged: .gray
        }
    }
}

/// No rules yet: what they're for, and two to start with.
private struct EmptyRules: View {
    let add: (BatteryRule) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SettingIcon(symbol: "wand.and.stars", color: RulesPane.color, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automate Your Battery")
                        .font(.headline)
                    Text(
                        "Pick a moment, like the battery getting low or the charger being plugged in, and what should happen then: turn on Low Power Mode, quit apps, change the charge limit or run a shortcut."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            HStack {
                ForEach(BatteryRule.suggestions, id: \.trigger) { suggestion in
                    Button {
                        add(suggestion)
                    } label: {
                        Label(Self.title(suggestion), systemImage: "plus")
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private static func title(_ rule: BatteryRule) -> String {
        switch rule.trigger {
        case .dropsTo(let level): String(localized: "Save Power at \(PercentFormat.level(level))")
        case .pluggedIn: String(localized: "Full Power When Charging")
        default: RuleText.trigger(rule.trigger)
        }
    }
}

/// Switching Low Power Mode without a password needs the helper.
private struct HelperNote: View {
    let lowPowerMode: LowPowerMode

    var body: some View {
        LabeledContent {
            Button(lowPowerMode.helperState == .requiresApproval ? "Open Login Items…" : "Allow…") { lowPowerMode.setUpHelper() }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow WatchMyBattery to switch Low Power Mode")
                    Text("Otherwise macOS asks for your password each time a rule switches it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "lock.shield.fill")
            }
            .labelStyle(InlineIconLabelStyle(color: .orange))
        }
    }
}

/// Where WatchMyBattery shows up in Shortcuts.
private struct ShortcutsTips: View {
    var body: some View {
        LabeledContent {
            Button("Open Shortcuts") {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
                    NSWorkspace.shared.open(url)
                }
            }
        } label: {
            SettingLabel("Use Your Own Shortcuts", symbol: "square.2.layers.3d.top.filled", color: .pink) {
                Text(
                    "Any rule can run one of your shortcuts. WatchMyBattery also adds its own actions to the Shortcuts app: get the battery level, the time left or the forecast, and switch Low Power Mode."
                )
            }
        }
    }
}
