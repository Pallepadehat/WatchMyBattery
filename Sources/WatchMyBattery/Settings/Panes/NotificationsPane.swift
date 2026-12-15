import AppKit
import BatteryKit
import SwiftUI

/// Every notification WatchMyBattery can send, each with its switch.
struct NotificationsPane: View {
    let model: AppModel

    var body: some View {
        Form {
            Section {
                LowBatteryRows(model: model)
            }
            Section {
                RunawayAppRows(model: model)
            }
            Section {
                MeetingWarningRows(model: model)
                InsightRows(model: model)
                WeeklySummaryRows(model: model)
            } header: {
                Text("Insights")
            } footer: {
                Text("Insights also show in the panel. They're worked out on this Mac, from what WatchMyBattery already measures.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                ChargedNotificationRows(model: model)
                SleepDrainNotificationRows(model: model)
                CellBalanceNotificationRows(model: model)
            } header: {
                Text("Battery")
            }
            Section {
                AccessoryLowBatteryRows(model: model)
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
        .task { await model.notifier.refreshAuthorization() }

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

/// "Charge before your meeting": on or off, how far ahead, and calendar access.
///
/// Turning it on doesn't bring up macOS's prompt by itself: the Calendar Access row below it says why access is
/// needed, and asks only when you click "Allow Access…".
private struct MeetingWarningRows: View {
    let model: AppModel

    private var calendar: CalendarWatcher { model.insights.calendar }

    var body: some View {
        @Bindable var settings = model.settings
        Toggle(isOn: $settings.warnsBeforeMeetings) {
            SettingLabel("Charge Before Meetings", symbol: "calendar.badge.clock", color: .red) {
                Text("When the battery won't last through your next meeting. Uses the Calendar app, and only reads when events start and end.")
            }
        }
        .requestsNotifications(whenOn: settings.warnsBeforeMeetings, from: model.notifier)
        .onAppear { calendar.refreshAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Back from System Settings, where access may have been turned on or off.
            calendar.refreshAccess()
            Task { await model.notifier.refreshAuthorization() }
        }

        if settings.warnsBeforeMeetings {
            CalendarAccessRow(calendar: calendar)

            // How far ahead only matters once there's a calendar to read.
            if calendar.access == .granted {
                Picker(selection: $settings.meetingWarningLead) {
                    ForEach(MeetingCheck.leadChoices, id: \.self) { minutes in
                        Text(Self.leadTitle(minutes)).tag(minutes)
                    }
                } label: {
                    Text("Warn")
                }
                .indentedUnderSetting()
            }

            if calendar.access == .granted, model.notifier.isDenied {
                LabeledContent {
                    Button("Open…") { model.notifier.openNotificationSettings() }
                } label: {
                    Label("Notifications are turned off, so it only shows in the panel.", systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(InlineIconLabelStyle(color: .orange))
                        .font(.caption)
                }
                .indentedUnderSetting()
            }
        }
    }

    /// "30 minutes before", "1 hour before", "1 hour, 30 minutes before".
    private static func leadTitle(_ minutes: Int) -> String {
        let duration = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return String(localized: "\(duration) before")
    }
}

/// Whether WatchMyBattery may read the calendar, laid out like the Low Power Mode helper's row, and the one place
/// that asks: "Allow…" brings up macOS's prompt; once that's been answered no, "Open…" goes to System Settings, since
/// macOS won't ask twice.
private struct CalendarAccessRow: View {
    let calendar: CalendarWatcher

    var body: some View {
        LabeledContent {
            switch calendar.access {
            case .granted:
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .labelStyle(InlineIconLabelStyle(color: .green))
            case .notDetermined:
                Button("Allow…") { Task { await calendar.requestAccess() } }
                    .disabled(calendar.isRequestingAccess)
            case .denied:
                Button("Open…") { calendar.openPrivacySettings() }
            }
        } label: {
            SettingLabel("Calendar Access", symbol: "calendar", color: .red) {
                if calendar.access == .denied {
                    Text("Turned off in System Settings › Privacy & Security › Calendars.")
                } else {
                    Text("Reads only when your meetings start and end. macOS asks you to allow it once.")
                }
            }
        }
    }
}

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
                    Text(ChargingPane.percent(level)).tag(level)
                }
            }
            .indentedUnderSetting()
            // A charge limit below it stops the battery first: the notification comes at the limit instead.
            if let limit = model.battery.chargeLimit, limit < settings.chargedLevel {
                Label("Your charge limit stops charging at \(ChargingPane.percent(limit)), so the notification comes then.", systemImage: "info.circle")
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
