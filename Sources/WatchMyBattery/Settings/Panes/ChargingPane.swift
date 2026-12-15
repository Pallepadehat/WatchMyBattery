import AppKit
import BatteryKit
import SwiftUI

/// The charge limit, a one-off charge to full, and the "charged" notification.
struct ChargingPane: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        let chargeLimit = model.chargeLimit
        Form {
            Section {
                if chargeLimit.isSupported {
                    ChargeLimitSlider(chargeLimit: chargeLimit, afterTopUp: settings.chargeLimitAfterTopUp)
                    if chargeLimit.isToppingUp {
                        LabeledContent {
                            Button("Restore Limit") { chargeLimit.cancelTopUp() }
                        } label: {
                            SettingLabel("Charging to 100% Once", symbol: "bolt.fill", color: .green) {
                                Text("Your \(Self.percent(settings.chargeLimitAfterTopUp)) limit comes back when you unplug.")
                            }
                        }
                    } else if chargeLimit.isLimited {
                        LabeledContent {
                            Button("Charge to 100%") { chargeLimit.chargeToFullOnce() }
                                .disabled(chargeLimit.isChanging)
                        } label: {
                            SettingLabel("Charge to Full Once", symbol: "bolt.fill", color: .green) {
                                Text("For a long day away from a charger. The limit comes back when you unplug.")
                            }
                        }
                    }
                    if let failure = chargeLimit.failure {
                        Label(failure, systemImage: "exclamationmark.triangle.fill")
                            .labelStyle(InlineIconLabelStyle(color: .orange))
                            .font(.caption)
                    }
                } else {
                    SettingLabel("Charge Limit", symbol: "battery.75percent", color: .gray) {
                        Text("Needs a Mac with Apple silicon and macOS 26.4 or later.")
                    }
                }
            } header: {
                Text("Charge Limit")
            } footer: {
                Text("macOS holds the limit itself, so it stays on when WatchMyBattery isn't running. It's the same setting as in System Settings › Battery.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .animation(.snappy, value: chargeLimit.isLimited)
            .animation(.snappy, value: chargeLimit.isToppingUp)

            Section {
                ChargingStatsLink(model: model)
            } header: {
                Text("Your Charging")
            }

            Section {
                ChargingChimeRows(settings: settings, chime: model.chime)
            } header: {
                Text("Sound")
            }

            Section {
                Toggle(isOn: $settings.showsChargeLimit) {
                    SettingLabel("Show in the Panel", symbol: "menubar.rectangle", color: .gray) {
                        Text("Change the limit right from the menu bar.")
                    }
                }
                .disabled(!chargeLimit.isSupported)
                LabeledContent {
                    Button("Open…") { model.openBatterySettings() }
                } label: {
                    SettingLabel("Battery Settings", symbol: SettingIcon.battery, color: .green) {
                        Text("Optimized Battery Charging and more, in System Settings.")
                    }
                }
            } footer: {
                PaneLinkFooter("A notification when it's charged is in", link: "Notifications") { model.settingsPane = .notifications }
            }
        }
        .onAppear { chargeLimit.refresh() }
    }

    static func percent(_ level: Int) -> String {
        (Double(level) / 100).formatted(.percent.precision(.fractionLength(0)))
    }
}

/// The charging chime: on or off, when it plays, and which sound, with a button to hear it.
private struct ChargingChimeRows: View {
    @Bindable var settings: AppSettings
    let chime: ChargingChime

    var body: some View {
        Toggle(isOn: $settings.playsChargingChime) {
            SettingLabel("Chime When Charging Starts or Stops", symbol: "speaker.wave.2.fill", color: .pink) {
                Text("A soft sound as you plug in or unplug, so you know without looking.")
            }
        }
        if settings.playsChargingChime {
            Picker(selection: $settings.chimeMoments) {
                ForEach(ChimeMoments.allCases) { moments in
                    Text(moments.title).tag(moments)
                }
            } label: {
                SettingLabel("Play When", symbol: "powerplug.fill", color: .gray) {
                    Text("Most MacBooks already chime when you plug in.")
                }
            }
            LabeledContent {
                HStack(spacing: 8) {
                    Picker("Sound", selection: $settings.chimeSound) {
                        ForEach(ChimeSound.allCases) { sound in
                            Text(sound.title).tag(sound)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button {
                        preview()
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .help("Play the sound")
                    .accessibilityLabel("Play the sound")
                }
            } label: {
                SettingLabel("Sound", symbol: "music.note", color: .pink) {
                    if settings.chimeSound == .watchMyBattery {
                        Text("Two notes, rising as you plug in and falling as you unplug.")
                    }
                }
            }
            .onChange(of: settings.chimeSound) { preview() }
        }
    }

    /// Plays the chime as you'll hear it: plugging in, or unplugging when that's the only time it plays.
    private func preview() {
        chime.play(settings.chimeMoments == .unpluggingOnly ? .unplugged : .pluggedIn, sound: settings.chimeSound)
    }
}

/// The charge limit as a stepped slider, like System Settings' own: from the lowest level macOS offers to 100%, which
/// is no limit. The change goes to macOS when the slider is let go, not on every step.
private struct ChargeLimitSlider: View {
    let chargeLimit: ChargeLimit
    let afterTopUp: Int

    /// Where the slider is while it's being dragged.
    @State private var draft: Double?
    @State private var isEditing = false
    /// When the last change was sent: the slider echoes values back as the limit catches up, and those aren't choices.
    @State private var lastCommit = Date.distantPast

    private var lower: Int { chargeLimit.choices.first ?? 80 }
    private var upper: Int { chargeLimit.choices.last ?? 100 }
    private var step: Int { chargeLimit.choices.count > 1 ? chargeLimit.choices[1] - chargeLimit.choices[0] : 5 }

    /// The limit shown: the one being dragged to, or during a one-off charge to full, the one coming back.
    private var shown: Int {
        if let draft { return Int(draft.rounded()) }
        return chargeLimit.isToppingUp && afterTopUp > 0 ? afterTopUp : chargeLimit.limit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent {
                HStack(spacing: 6) {
                    if chargeLimit.isChanging {
                        ProgressView().controlSize(.small)
                    }
                    Text(shown >= ChargeLimitClient.Levels.noLimit ? String(localized: "Off") : ChargingPane.percent(shown))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(shown)))
                        .foregroundStyle(.secondary)
                }
            } label: {
                SettingLabel("Charge Limit", symbol: symbol, color: .green) {
                    Text(subtitle)
                }
            }

            HStack(spacing: 10) {
                Text(ChargingPane.percent(lower))
                Slider(value: binding, in: Double(lower)...Double(upper), step: Double(step)) {
                    Text("Charge Limit")
                } onEditingChanged: { editing in
                    isEditing = editing
                    if !editing { commit() }
                }
                .labelsHidden()
                Text(ChargingPane.percent(upper))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .indentedUnderSetting()
            .disabled(chargeLimit.isChanging)
        }
        .accessibilityElement(children: .contain)
    }

    private var binding: Binding<Double> {
        Binding(
            get: { Double(shown) },
            set: { value in
                if isEditing {
                    draft = value
                    return
                }
                // From the keyboard or VoiceOver there's no drag to wait for. Anything else outside a drag is the
                // slider echoing the old value while macOS takes the new one: never send that back.
                guard Int(value.rounded()) != shown, !chargeLimit.isChanging, Date.now.timeIntervalSince(lastCommit) > 1.5 else { return }
                draft = value
                commit()
            })
    }

    private func commit() {
        guard let draft else { return }
        self.draft = nil
        let level = chargeLimit.choices.min { abs(Double($0) - draft) < abs(Double($1) - draft) } ?? Int(draft)
        guard level != chargeLimit.limit || chargeLimit.isToppingUp else { return }
        lastCommit = .now
        chargeLimit.set(level)
    }

    private var symbol: String {
        switch shown {
        case ..<85: "battery.75percent"
        case ..<100: "battery.100percent"
        default: "battery.100percent.bolt"
        }
    }

    private var subtitle: String {
        if shown >= ChargeLimitClient.Levels.noLimit {
            return String(localized: "Charges all the way. A limit keeps the battery from sitting full, which wears it fastest.")
        }
        return String(localized: "Stops charging at \(ChargingPane.percent(shown)) while plugged in, so the battery lasts longer.")
    }
}
