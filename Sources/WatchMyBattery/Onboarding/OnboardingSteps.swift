import BatteryKit
import SwiftUI

// The setup's pages (`OnboardingView.Step`), one view each, built from `SetupGroup`, `SetupRow` and `PanelThumbnail`.
// The first page is only its title.

// MARK: - How much

/// The kits as three pictures of the panel side by side, to pick from by looking.
struct AmountStep: View {
    let settings: AppSettings
    let wallpaper: Wallpaper

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            ForEach(FeatureSet.Kit.allCases) { kit in
                KitChoice(kit: kit, wallpaper: wallpaper, isChosen: settings.features.kit == kit) {
                    withAnimation(.smooth(duration: 0.25)) { settings.apply(kit) }
                }
            }
        }
    }

    private struct KitChoice: View {
        let kit: FeatureSet.Kit
        let wallpaper: Wallpaper
        let isChosen: Bool
        let choose: () -> Void

        var body: some View {
            Button(action: choose) {
                VStack(spacing: 12) {
                    PanelThumbnail(features: kit.features, wallpaper: wallpaper)
                        .frame(height: 284)
                        .padding(5)
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 3)
                                .opacity(isChosen ? 1 : 0)
                        }
                    VStack(spacing: 3) {
                        Text(kit.title)
                            .font(.system(size: 13, weight: .semibold))
                        Text(kit.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        }
    }
}

// MARK: - Features

/// Every feature with its switch, beside the panel it makes.
struct FeaturesStep: View {
    let settings: AppSettings
    let wallpaper: Wallpaper

    var body: some View {
        HStack(spacing: 24) {
            PanelThumbnail(features: settings.features, wallpaper: wallpaper, scale: 0.56)
                .frame(width: 226)
            SetupGroup {
                ForEach(AppFeature.allCases) { feature in
                    SetupToggle(
                        title: feature.title, detail: feature.summary, symbol: feature.symbol, color: feature.color,
                        isFirst: feature == AppFeature.allCases.first, height: 47, isOn: settings.binding(for: feature))
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - The menu bar

struct MenuBarStep: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        VStack(spacing: 24) {
            // The same picker as Settings › Menu Bar: each style on a slice of menu bar, with what's beside it.
            MenuBarStylePicker(snapshot: model.battery.snapshot, settings: settings, watts: model.powerDraw.watts)
            SetupGroup {
                SetupRow(title: "Beside It", detail: "Or nothing, for just the icon.", symbol: "textformat", color: .blue, isFirst: true) {
                    Picker("Beside It", selection: Binding(get: { settings.effectiveMenuBarLabel }, set: { settings.menuBarLabel = $0 })) {
                        ForEach(MenuBarLabel.allCases) { label in
                            if label != .none || settings.menuBarIconStyle != .textOnly {
                                Text(label.title).tag(label)
                            }
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                SetupToggle(
                    title: "Colorful States", detail: "Green charging, yellow in Low Power Mode, red when low.", symbol: "paintpalette.fill",
                    color: .orange, isOn: $settings.usesColor)
                // Its styles are for Settings › Menu Bar: one switch is enough here.
                SetupToggle(
                    title: "Charging Animation", detail: "In the menu bar and the panel.", symbol: "bolt.fill", color: .green,
                    isOn: $settings.showsChargingAnimation)
            }
        }
        .frame(width: 520)
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Notifications

/// The notifications of the features that are on.
struct NotificationsStep: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        VStack(spacing: 14) {
            SetupGroup {
                SetupToggle(
                    title: "Low Battery", detail: "When it runs low, naming the app using the most.", symbol: SettingIcon.lowBattery, color: .red,
                    isFirst: true, isOn: $settings.notifiesWhenLow
                )
                .requestsNotifications(whenOn: settings.notifiesWhenLow, from: model.notifier)
                SetupToggle(
                    title: "Charged", detail: "At \(PercentFormat.level(settings.chargedLevel)), so you can unplug.", symbol: "powerplug.fill",
                    color: .green, isOn: $settings.notifiesWhenCharged
                )
                .requestsNotifications(whenOn: settings.notifiesWhenCharged, from: model.notifier)
                if settings.isOn(.accessories) {
                    SetupToggle(
                        title: "Accessories Running Low",
                        detail: "AirPods, a Magic Mouse or keyboard, at \(PercentFormat.level(settings.accessoryLowBatteryLevel)).",
                        symbol: "airpodspro", color: .cyan, isOn: $settings.notifiesWhenAccessoryLow
                    )
                    .requestsNotifications(whenOn: settings.notifiesWhenAccessoryLow, from: model.notifier)
                }
                if settings.isOn(.history) {
                    SetupToggle(
                        title: "Apps Using a Lot", detail: "When one keeps draining it, with a button to quit it.", symbol: "flame.fill",
                        color: .orange, isOn: $settings.notifiesAboutRunawayApps
                    )
                    .requestsNotifications(whenOn: settings.notifiesAboutRunawayApps, from: model.notifier)
                }
            }
            if model.notifier.isDenied {
                Label("Notifications are off for WatchMyBattery in System Settings.", systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(InlineIconLabelStyle(color: .orange))
                    .font(.caption)
            }
        }
        .frame(width: 520)
        .frame(maxHeight: .infinity)
        .onAppearAndReturn { Task { await model.notifier.refreshAuthorization() } }
    }
}

// MARK: - Finishing touches

struct FinishingStep: View {
    let model: AppModel

    var body: some View {
        SetupGroup {
            SetupToggle(
                title: "Open at Login", detail: "Keep the battery in your menu bar.", symbol: "power", color: .green, isFirst: true,
                isOn: Binding(get: { model.launchAtLogin.isEnabled }, set: { model.launchAtLogin.setEnabled($0) }))
            SetupRow(title: "Keyboard Shortcut", detail: "Opens and closes the panel from any app.", symbol: "command", color: .gray) {
                ShortcutRecorder(model: model)
            }
            if model.isBuiltInBatteryShown != false {
                SetupRow(
                    title: "Hide macOS's Battery", detail: "So there's one battery up there. Control Center › Battery.",
                    symbol: "rectangle.topthird.inset.filled", color: .blue
                ) {
                    Button("Open…") { model.openControlCenterSettings() }
                }
            }
        }
        .frame(width: 520)
        .frame(maxHeight: .infinity)
        .onAppearAndReturn {
            model.launchAtLogin.refresh()
            model.refreshBuiltInBatteryShown()
        }
    }
}

// MARK: - Ready

/// Where to find it: the panel, as it was just put together, dropping down from the menu bar.
struct ReadyStep: View {
    let features: FeatureSet
    let wallpaper: Wallpaper
    /// Open from the start: for the previews.
    let skipsOpening: Bool

    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PanelThumbnail(features: features, wallpaper: wallpaper, scale: 0.56, isOpen: isOpen || skipsOpening || reduceMotion)
            .frame(width: 520, height: 330)
            .animation(.smooth(duration: 0.45).delay(0.45), value: isOpen)
            .onAppear { isOpen = true }
    }
}
