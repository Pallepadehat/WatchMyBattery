import AppKit
import BatteryKit
import SwiftUI

/// Every notification WatchMyBattery can send, each with its switch.
struct NotificationsPane: View {
    let model: AppModel

    var body: some View {
        let settings = model.settings
        Form {
            Section {
                LowBatteryRows(model: model)
            }
            if settings.isOn(.history) {
                Section {
                    RunawayAppRows(model: model)
                }
            }
            if settings.isOn(.insights) {
                Section {
                    InsightRows(model: model)
                    WeeklySummaryRows(model: model)
                } header: {
                    Text("Insights")
                } footer: {
                    Text("Insights also show in the panel. They're worked out on this Mac, from what WatchMyBattery already measures.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                ChargedNotificationRows(model: model)
                if settings.isOn(.sleep) {
                    SleepDrainNotificationRows(model: model)
                    KeptAwakeNotificationRows(model: model)
                }
                if settings.isOn(.health) { CellBalanceNotificationRows(model: model) }
            } header: {
                Text("Battery")
            } footer: {
                if settings.features.kit != .everything {
                    PaneLinkFooter("More notifications come with the parts you turn on in", link: "Features") { model.settingsPane = .features }
                }
            }
            if settings.isOn(.accessories) {
                Section {
                    AccessoryLowBatteryRows(model: model)
                }
            }
        }
    }
}

// MARK: - Low battery

/// The low battery notification: on or off, and at which levels.
private struct LowBatteryRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.notifiesWhenLow) {
            SettingLabel("Low Battery", symbol: SettingIcon.lowBattery, color: .red) {
                Text("A notification naming the app using the most energy, with a button to quit it.")
            }
        }
        .requestsNotifications(whenOn: settings.notifiesWhenLow, from: model.notifier)
        .onAppearAndReturn { Task { await model.notifier.refreshAuthorization() } }

        if settings.notifiesWhenLow {
            LabeledContent("Notify At") {
                HStack(spacing: 4) {
                    ForEach(AppSettings.lowBatteryChoices.reversed(), id: \.self) { level in
                        LevelChip(level: level, isOn: settings.lowBatteryLevels.contains(level)) {
                            toggle(level)
                        }
                    }
                }
            }
            .indentedUnderSetting()

            NotificationsDeniedRow(notifier: model.notifier)
        }
    }

    private func toggle(_ level: Int) {
        var levels = Set(model.settings.lowBatteryLevels)
        if levels.contains(level) {
            // Keep at least one, or the switch above would be on for nothing.
            guard levels.count > 1 else { return }
            levels.remove(level)
        } else {
            levels.insert(level)
        }
        model.settings.lowBatteryLevels = levels.sorted(by: >)
    }
}

// MARK: - Apps using a lot

/// The runaway app notification, which needs the history's measurements.
private struct RunawayAppRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.notifiesAboutRunawayApps) {
            SettingLabel("Apps Using a Lot of Energy", symbol: "flame.fill", color: .orange) {
                Text("A notification when an app keeps using a lot of power on battery for a while, with a button to quit it. Not for the app you're using.")
            }
        }
        .disabled(!settings.recordsHistory)
        .requestsNotifications(whenOn: settings.notifiesAboutRunawayApps, from: model.notifier)

        if !settings.recordsHistory {
            NeedsHistoryNote()
        } else if settings.notifiesAboutRunawayApps {
            NotificationsDeniedRow(notifier: model.notifier)
        }
    }
}

// MARK: - Insights

/// "More than usual" and "a new app", which need the history's two weeks.
private struct InsightRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.notifiesAboutUnusualDrain) {
            SettingLabel("More Than Usual", symbol: "chart.line.uptrend.xyaxis", color: .purple) {
                Text(
                    "When the Mac uses clearly more power than it usually does at this time of day, and which app is behind it. Once it knows what's usual, after about a week."
                )
            }
        }
        .disabled(!settings.recordsHistory)
        .requestsNotifications(whenOn: settings.notifiesAboutUnusualDrain, from: model.notifier)

        Toggle(isOn: $settings.notifiesAboutNewApps) {
            SettingLabel("New Apps Using a Lot", symbol: "sparkles", color: .blue) {
                Text("When an app that hadn't used much battery in the last two weeks is now among the hungriest.")
            }
        }
        .disabled(!settings.recordsHistory)
        .requestsNotifications(whenOn: settings.notifiesAboutNewApps, from: model.notifier)

        if !settings.recordsHistory {
            NeedsHistoryNote()
        } else if settings.notifiesAboutUnusualDrain || settings.notifiesAboutNewApps {
            NotificationsDeniedRow(notifier: model.notifier)
        }
    }
}

/// A notification on Monday morning with the week before at a glance.
private struct WeeklySummaryRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.notifiesWeeklySummary) {
            SettingLabel("Weekly Summary", symbol: "calendar.badge.clock", color: .pink) {
                Text("On Monday morning: last week's time on battery, how much it used compared with the week before, and the apps that used the most.")
            }
        }
        .disabled(!settings.recordsHistory)
        .requestsNotifications(whenOn: settings.notifiesWeeklySummary, from: model.notifier)
    }
}

// MARK: - Battery

/// A heads-up when the battery's cells drift apart (see ``CellBalance``): here, and on Stats › Health's Cell Balance
/// page.
struct CellBalanceNotificationRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.notifiesAboutCellBalance) {
            SettingLabel("Cells Drifting Apart", symbol: VitalsPage.cells.symbol, color: VitalsPage.cells.color) {
                Text("When the battery's cells stay further apart at rest than a healthy battery's, an early sign of a weak cell. At most once a month.")
            }
        }
        .disabled(!settings.recordsHistory)
        .requestsNotifications(whenOn: settings.notifiesAboutCellBalance, from: model.notifier)
        if !settings.recordsHistory {
            NeedsHistoryNote()
        }
    }
}

/// The Cell Balance page's own section for the notification.
struct CellBalanceNotificationSection: View {
    let model: AppModel

    var body: some View {
        Section {
            CellBalanceNotificationRows(model: model)
        } header: {
            Text("Notify")
        }
    }
}

/// The "charged to" notification: on or off, and at which level.
private struct ChargedNotificationRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.notifiesWhenCharged) {
            SettingLabel("When It's Charged", symbol: "bolt.badge.checkmark.fill", color: .green) {
                Text("A notification when the battery reaches a level, to unplug.")
            }
        }
        .requestsNotifications(whenOn: settings.notifiesWhenCharged, from: model.notifier)
        if settings.notifiesWhenCharged {
            Picker("Notify At", selection: $settings.chargedLevel) {
                ForEach(AppSettings.chargedLevelChoices, id: \.self) { level in
                    Text(PercentFormat.level(level)).tag(level)
                }
            }
            .indentedUnderSetting()
            // A charge limit below it stops the battery first: the notification comes at the limit instead.
            if let limit = model.battery.chargeLimit, limit < settings.chargedLevel {
                Label("Your charge limit stops charging at \(PercentFormat.level(limit)), so the notification comes then.", systemImage: "info.circle")
                    .labelStyle(InlineIconLabelStyle(color: .secondary))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .indentedUnderSetting()
            }
            NotificationsDeniedRow(notifier: model.notifier)
        }
    }
}

/// The notification after a sleep that used much more than it should.
private struct SleepDrainNotificationRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.notifiesAboutSleepDrain) {
            SettingLabel("Heavy Drain While Asleep", symbol: "moon.haze.fill", color: .indigo) {
                Text("A notification on waking when the Mac used much more battery asleep than it should.")
            }
        }
        .requestsNotifications(whenOn: settings.notifiesAboutSleepDrain, from: model.notifier)
        if settings.notifiesAboutSleepDrain {
            NotificationsDeniedRow(notifier: model.notifier)
        }
    }
}

/// The notification when an app has kept the Mac awake for hours: on or off, and after how long.
private struct KeptAwakeNotificationRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.notifiesWhenKeptAwake) {
            SettingLabel("Kept Awake for Hours", symbol: "cup.and.saucer.fill", color: .brown) {
                Text("When an app you're not using has kept the Mac awake on battery for hours. Once each time it does.")
            }
        }
        .disabled(!settings.recordsHistory)
        .requestsNotifications(whenOn: settings.notifiesWhenKeptAwake, from: model.notifier)
        if !settings.recordsHistory {
            NeedsHistoryNote()
        } else if settings.notifiesWhenKeptAwake {
            Picker("Notify After", selection: $settings.keptAwakeHours) {
                ForEach(AppSettings.keptAwakeHoursChoices, id: \.self) { hours in
                    Text(DurationText.spoken(Double(hours) * 3600)).tag(hours)
                }
            }
            .indentedUnderSetting()
            NotificationsDeniedRow(notifier: model.notifier)
        }
    }
}

// MARK: - Accessories

/// The accessory low battery notification: on or off, and at which level.
private struct AccessoryLowBatteryRows: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.notifiesWhenAccessoryLow) {
            SettingLabel("Accessories Running Low", symbol: "airpodspro", color: .cyan) {
                Text("A notification when AirPods, a Magic Mouse or another accessory needs charging.")
            }
        }
        .requestsNotifications(whenOn: settings.notifiesWhenAccessoryLow, from: model.notifier)

        if settings.notifiesWhenAccessoryLow {
            LabeledContent("Notify At") {
                HStack(spacing: 4) {
                    ForEach(AppSettings.accessoryLowBatteryChoices.reversed(), id: \.self) { level in
                        LevelChip(level: level, isOn: settings.accessoryLowBatteryLevel == level) {
                            settings.accessoryLowBatteryLevel = level
                        }
                    }
                }
            }
            .indentedUnderSetting()

            NotificationsDeniedRow(notifier: model.notifier)
        }
    }
}
