import BatteryKit
import SwiftUI

/// The panel that opens from the menu bar: the battery, the apps draining
/// it, and a few shortcuts. Laid out like the built-in Battery menu.
struct BatteryPanelView: View {
    let model: AppModel
    let close: () -> Void

    /// The app under the pointer (or being dragged): the time row previews quitting it.
    @State private var focusedApp: AppUsage?

    static let width: CGFloat = 320
    private static let inset: CGFloat = 16
    /// Every detail row is this tall, the height of the Low Power Mode switch, so they line up evenly.
    private static let rowHeight: CGFloat = 18
    private static let rowSpacing: CGFloat = 4

    private var snapshot: BatterySnapshot { model.battery.snapshot }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Everything at its natural height when the screen has room; on a shorter one the middle scrolls,
        // while the header and the menu items stay put, the way a long menu does.
        PanelHeightLimit(maxHeight: model.panelMaxHeight) {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.horizontal, Self.inset)
                    .padding(.top, 14)

                if model.panelMaxHeight.isFinite {
                    ScrollView(.vertical) {
                        scrollingContent
                            .padding(.bottom, 10)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    // No system scroller: with a mouse attached (or "Show scroll bars: Always"), it took a strip of the
                    // panel's width the moment the content outgrew it, an app's card opening, say, so everything
                    // reflowed and jumped, and jumped back when it fit again. The soft fades and the chevron show
                    // there's more.
                    .scrollIndicators(.never)
                    .modifier(ScrollAffordances())
                } else {
                    // No screen to fit (the preview renderer, which can't draw a scroll view): just the content.
                    scrollingContent
                        .padding(.bottom, 10)
                }

                footer
            }
        }
        .frame(width: Self.width)
        .animation(.smooth(duration: 0.6), value: snapshot)
        .animation(.snappy(duration: 0.3), value: model.usage.refusal)
        .animation(.snappy(duration: 0.3), value: model.lowPowerMode.suggests(for: snapshot))
        .animation(.snappy(duration: 0.3), value: InsightCards.hasAny(model.insights))
        .animation(.snappy(duration: 0.35), value: model.accessories.accessories.map(\.id))
        .animation(.snappy(duration: 0.3), value: model.usage.inspectedApp)
        .animation(.snappy(duration: 0.3), value: model.chargeLimit.isSupported)
        .animation(.snappy(duration: 0.3), value: chargingNote)
        .animation(.snappy(duration: 0.3), value: model.battery.adapter)
        // Read a moment after the panel opens: they slide in rather than pop.
        .animation(.snappy(duration: 0.3), value: model.battery.health)
        .animation(.snappy(duration: 0.3), value: SleepSection.applies(to: model.sleep))
        .animation(.snappy(duration: 0.3), value: model.updater.availableVersion)
    }

    /// Why charging is paused or slow, when there's something to say.
    private var chargingNote: ChargingNote? { model.chargingNote }

    /// How much of the battery an app used over the last day, from the history, for its card: `nil` when it used
    /// none, or before this Mac's rate is known.
    private func lastDayCost(of app: AppUsage) -> String? {
        let key = BatteryHistory.AppIdentity(name: app.name, bundleIdentifier: app.bundleIdentifier).key
        let now = Date()
        // The same ledger as the panel's "Last 24 Hours", so the card says what the list says.
        let ledger = model.history.profile.ledger(from: now.addingTimeInterval(-BatteryHistory.retention), to: now)
        guard let app = ledger.app(key), app.joules > 0 else { return nil }
        return HistoryText.batteryUse(joules: app.joules, rate: ledger.rate)
    }

    /// The gauge, the details and the sections: the part that scrolls when the screen is short.
    @ViewBuilder private var scrollingContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if snapshot.hasBattery {
                BatteryGauge(
                    snapshot: snapshot,
                    apps: model.usage.apps,
                    estimates: model.estimates,
                    centerLabel: model.settings.centerLabel,
                    usesColor: model.settings.usesColor,
                    animatesCharging: model.settings.showsChargingAnimation && model.isPanelOpen,
                    holdingMotion: model.settings.holdingMotion,
                    focusedApp: $focusedApp,
                    quit: { quit($0, asking: model.settings.confirmsQuit) },
                    confirmQuit: { quit($0, asking: true) },
                    exclude: { app in withAnimation(.snappy) { model.exclude(app) } },
                    systemWatts: model.settings.showsSystemSlice ? model.usage.systemSliceWatts : nil,
                    hideSystem: { withAnimation(.snappy) { model.settings.showsSystemSlice = false } },
                    inspectedApp: model.usage.inspectedApp,
                    inspect: { app in
                        withAnimation(.snappy(duration: 0.3)) {
                            model.usage.inspected = model.usage.inspected?.id == app.id ? nil : app
                        }
                    },
                    isSystemInspected: model.usage.isInspectingSystem,
                    inspectSystem: { withAnimation(.snappy(duration: 0.3)) { model.usage.isInspectingSystem.toggle() } }
                )
                // Apps coming and going slide in and out of the battery, and only the battery animates for it: apps trading
                // places as their draw wobbles don't animate at all. Animating the whole panel for every reordering (most
                // samples, every two seconds) kept it drawing at the display's frame rate about a third of the time.
                .animation(.smooth(duration: 0.45), value: Set(model.usage.apps.map(\.id)))
                .padding(.horizontal, Self.inset)
                .padding(.top, 14)

                if let app = inspectedApp {
                    AppDetailCard(
                        app: app, processes: model.usage.inspectedProcesses,
                        lastDay: model.settings.recordsHistory ? lastDayCost(of: app) : nil,
                        openHistory: model.settings.recordsHistory
                            ? {
                                close()
                                model.openHistory(app: BatteryHistory.AppIdentity(name: app.name, bundleIdentifier: app.bundleIdentifier).key)
                            } : nil,
                        quit: { quit(app, asking: model.settings.confirmsQuit) },
                        forceQuit: { withAnimation(.snappy) { model.usage.forceQuit(app.id) } },
                        close: { withAnimation(.snappy(duration: 0.3)) { model.usage.inspected = nil } }
                    )
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if model.usage.isInspectingSystem {
                    SystemDetailCard(
                        breakdown: model.usage.systemBreakdown, totalWatts: model.usage.systemWatts, restWatts: model.usage.systemSliceWatts,
                        openDisplaySettings: {
                            close()
                            SystemSettings.open(.displays)
                        },
                        close: { withAnimation(.snappy(duration: 0.3)) { model.usage.isInspectingSystem = false } }
                    )
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // The details, one rhythm for all of them: a label on the left, its value on the right.
                VStack(spacing: Self.rowSpacing) {
                    if ChargeProgressRow.applies(to: snapshot) {
                        ChargeProgressRow(
                            snapshot: snapshot, usesColor: model.settings.usesColor,
                            animates: model.settings.showsChargingAnimation && model.isPanelOpen && !snapshot.isLowPowerModeOn && !reduceMotion
                        )
                        .padding(.top, 2)
                        .padding(.bottom, 6)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if TimeRow.applies(to: snapshot) {
                        TimeRow(snapshot: snapshot, estimate: model.battery.estimate, estimates: model.estimates, focusedApp: focusedApp)
                            .frame(minHeight: Self.rowHeight)
                    }
                    if let adapter = model.battery.adapter {
                        ChargerRow(adapter: adapter, chargerWatts: model.usage.chargerWatts, note: chargingNote)
                            .frame(minHeight: Self.rowHeight)
                            .transition(.opacity)
                    }
                    if let health = model.battery.health, !health.isEmpty {
                        HealthRow(health: health)
                            .frame(minHeight: Self.rowHeight)
                            .transition(.opacity)
                    }
                    if model.settings.showsChargeLimit, model.chargeLimit.isSupported {
                        ChargeLimitRow(chargeLimit: model.chargeLimit)
                            .frame(minHeight: Self.rowHeight)
                            .transition(.opacity)
                    }
                    if model.settings.showsBatteryReadings {
                        BatteryReadingsRows(battery: model.battery, usesColor: model.settings.usesColor, rowHeight: Self.rowHeight)
                    }
                    if model.lowPowerMode.isSupported {
                        LowPowerModeRow(isOn: snapshot.isLowPowerModeOn, isChanging: model.lowPowerMode.isChanging) { on in
                            setLowPowerMode(on)
                        }
                        .frame(minHeight: Self.rowHeight)
                    }
                }
                .padding(.horizontal, Self.inset)
                .padding(.top, 6)
                // The readings rows show them, and a plugged-in Mac needs them to tell why charging is paused.
                .modifier(
                    BatteryReadingsRefresh(
                        battery: model.battery, isActive: model.isPanelOpen && (model.settings.showsBatteryReadings || snapshot.isPluggedIn)))

                if let chargingNote {
                    ChargingNoteCard(note: chargingNote)
                        .padding(.horizontal, 10)
                        .padding(.top, 10)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if model.lowPowerMode.suggests(for: snapshot) {
                    LowPowerSuggestion(
                        turnOn: { setLowPowerMode(true) },
                        dismiss: { withAnimation(.snappy) { model.lowPowerMode.isSuggestionDismissed = true } }
                    )
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if model.settings.showsInsights, InsightCards.hasAny(model.insights) {
                    InsightCards(
                        insights: model.insights, snapshot: snapshot,
                        turnOnLowPowerMode: model.lowPowerMode.isSupported ? { setLowPowerMode(true) } : nil
                    )
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if let refusal = model.usage.refusal {
                    RefusalNotice(
                        refusal: refusal,
                        show: {
                            close()
                            model.usage.showRefusedApp()
                        },
                        forceQuit: { withAnimation(.snappy) { model.usage.forceQuit(refusal.id) } },
                        dismiss: { withAnimation(.snappy) { model.usage.dismissRefusal() } }
                    )
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .transition(.asymmetric(insertion: .scale(scale: 0.96, anchor: .top).combined(with: .opacity), removal: .opacity))
                }

                accessoriesSection

                if model.settings.showsSleep, SleepSection.applies(to: model.sleep) {
                    Divider()
                        .padding(.horizontal, Self.inset)
                        .padding(.top, 10)
                    SleepSection(sleep: model.sleep, usesColor: model.settings.usesColor, rowHeight: Self.rowHeight)
                        .padding(.horizontal, Self.inset)
                        .padding(.top, 8)
                        .transition(.opacity)
                }

                if model.settings.recordsHistory {
                    @Bindable var settings = model.settings
                    Divider()
                        .padding(.horizontal, Self.inset)
                        .padding(.top, 10)
                    HistorySection(
                        recorder: model.history, snapshot: snapshot, usesColor: model.settings.usesColor, isVisible: model.isPanelOpen,
                        isExpanded: $settings.showsHistory, range: $settings.historyRange,
                        forecast: settings.showsForecast ? model.forecast : nil,
                        openHistory: { key in
                            close()
                            model.openHistory(app: key)
                        }
                    )
                    .padding(.horizontal, Self.inset)
                    .padding(.top, 8)
                }
            } else {
                Text("This Mac doesn't have a battery.")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Self.inset)
                    .padding(.vertical, 12)
                accessoriesSection
            }

            if let version = model.updater.availableVersion {
                UpdateBanner(version: version) {
                    close()
                    model.updater.installUpdate()
                }
                .padding(.horizontal, 10)
                .padding(.top, 10)
            }

            if model.showsReplaceTip {
                ReplaceTip(
                    open: {
                        close()
                        model.openControlCenterSettings()
                    },
                    dismiss: {
                        withAnimation(.snappy) { model.settings.showsReplaceTip = false }
                    }
                )
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// The menu items, always in view at the bottom.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
                .padding(.horizontal, Self.inset)
                .padding(.bottom, 5)

            VStack(spacing: 0) {
                MenuRow("Battery Settings…") {
                    close()
                    model.openBatterySettings()
                }
                MenuRow("WatchMyBattery Settings…") {
                    close()
                    model.openSettings()
                }
            }
            .padding(.horizontal, 5)
            .padding(.bottom, 5)
        }
    }

    /// The app whose slice was clicked, until its card is closed or it quits.
    private var inspectedApp: AppUsage? { model.usage.inspected }

    /// Connected accessories with a battery, when there are any.
    @ViewBuilder private var accessoriesSection: some View {
        let accessories = model.accessories.accessories
        if model.settings.showsAccessories, !accessories.isEmpty {
            Divider()
                .padding(.horizontal, Self.inset)
                .padding(.top, 10)
            AccessoriesSection(accessories: accessories, monitor: model.accessories)
                .padding(.horizontal, Self.inset)
                .padding(.top, 8)
                .transition(.opacity)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text("Battery")
                    .font(.system(size: 13, weight: .bold))
                if LaunchOptions.isIsolated {
                    // An end-to-end check's copy, next to the real app: say so, so nobody mistakes its blank settings.
                    Text(verbatim: "Test copy")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.orange.opacity(0.2), in: .capsule)
                        .foregroundStyle(.orange)
                }
                Spacer()
                if snapshot.hasBattery {
                    Text(snapshot.level, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText(value: snapshot.level))
                }
            }
            // Like the system's Battery menu, the state goes with the power source ("Fully Charged"), so the rows
            // below only hold values. Low Power Mode has its own switch, so the header doesn't repeat it.
            Text(powerSourceDescription)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private var powerSourceDescription: LocalizedStringKey {
        switch (snapshot.powerSource, snapshot.chargeState) {
        case (.battery, _): "Power Source: Battery"
        case (.powerAdapter, .charged): "Power Source: Power Adapter · Fully Charged"
        // Held at its target on purpose, or resting just short of it: the charge bar or a note says so, so "Not Charging"
        // would only alarm.
        case (.powerAdapter, .notCharging) where snapshot.hasChargeLimit && snapshot.isAtTarget: "Power Source: Power Adapter"
        case (.powerAdapter, .notCharging) where chargingNote?.isResting == true: "Power Source: Power Adapter"
        case (.powerAdapter, .notCharging): "Power Source: Power Adapter · Not Charging"
        case (.powerAdapter, _): "Power Source: Power Adapter"
        }
    }

    /// With the helper allowed, the switch just flips. Otherwise a password prompt or System Settings
    /// is about to take focus, so the panel steps aside.
    private func setLowPowerMode(_ on: Bool) {
        model.lowPowerMode.refreshHelperState()
        if model.lowPowerMode.helperState != .enabled { close() }
        model.setLowPowerMode(on)
    }

    /// Quits an app dragged out of the panel (or deleted with the keyboard), asking first when `asking`.
    private func quit(_ app: AppUsage, asking: Bool) {
        focusedApp = nil
        guard asking else {
            model.usage.quit(app)
            return
        }
        close()
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(localized: "Quit \(app.name)?")
        alert.informativeText = String(localized: "\(app.name) will close. If it has unsaved changes, it will ask what to do with them.")
        alert.icon = app.icon
        alert.addButton(withTitle: String(localized: "Quit"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = String(localized: "Don't ask again")
        let response = alert.runModal()
        if alert.suppressionButton?.state == .on { model.settings.confirmsQuit = false }
        if response == .alertFirstButtonReturn { model.usage.quit(app) }
    }
}

/// "Time left 4:10–5:20", or "4:50 +1:10" with what quitting the focused app would add; while charging, "Until full
/// 80% in 25m · 1:05".
private struct TimeRow: View {
    let snapshot: BatterySnapshot
    /// What the time stands on: the forecast's range, or the charge curve's.
    let estimate: BatteryMonitor.Estimate
    let estimates: Estimates
    let focusedApp: AppUsage?

    /// Only on battery and while charging; when it's full or holding its charge, the header says so instead.
    static func applies(to snapshot: BatterySnapshot) -> Bool {
        snapshot.chargeState == .discharging || snapshot.chargeState == .charging
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
            Spacer(minLength: 8)
            if !isPreviewingQuit, let detail {
                Text(detail)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .transition(.opacity)
            }
            Text(value)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
            if let gained, gained >= 60 {
                Text(TimeFormat.gain(gained))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(.green)
                    .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            }
        }
        .font(.system(size: 12))
        .animation(.snappy(duration: 0.25), value: focusedApp?.id)
        .animation(.snappy(duration: 0.25), value: snapshot)
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(accessibilityValue)
    }

    private var gained: TimeInterval? {
        focusedApp.map { estimates.timeGained(byQuitting: $0.watts) }
    }

    /// Showing what quitting the app under the pointer would give: one figure and the gain, no range.
    private var isPreviewingQuit: Bool { (gained ?? 0) >= 60 }

    private var title: LocalizedStringKey {
        if let focusedApp, isPreviewingQuit { return "Without \(focusedApp.name)" }
        guard snapshot.chargeState == .charging else { return "Time left" }
        return snapshot.hasChargeLimit ? "Until \(Self.percent(snapshot.chargeTarget))" : "Until full"
    }

    /// The range, while it isn't sure and nothing's being previewed.
    private var range: ClosedRange<TimeInterval>? {
        guard estimate.replacesTime, !isPreviewingQuit, snapshot.chargeState == .discharging else { return nil }
        return estimate.forecast?.timeLeft.range
    }

    private var value: String {
        if let range { return TimeFormat.range(range) }
        return snapshot.timeRemaining.map(TimeFormat.clock) ?? String(localized: "Calculating…")
    }

    /// While charging, on the way to the time: "80% in 25m ·" while charging is still at full speed, or the clock
    /// time it should get there, "at 14:20 ·".
    private var detail: String? {
        guard estimate.replacesTime, snapshot.chargeState == .charging, let charge = estimate.charge else { return nil }
        if let slows = charge.slowsAt {
            return String(localized: "\(Self.percent(slows.level)) in \(TimeFormat.compact(slows.time)) ·")
        }
        guard charge.toTarget >= 15 * 60 else { return nil }
        return String(localized: "at \(Self.clockTime(after: charge.toTarget)) ·")
    }

    private var help: Text {
        if isPreviewingQuit { return Text("What quitting it would give back, at the pace your Mac is going now.") }
        if snapshot.chargeState == .charging {
            guard estimate.replacesTime, let charge = estimate.charge else { return Text("macOS's own estimate.") }
            return Self.chargingHelp(charge)
        }
        guard estimate.replacesTime, let forecast = estimate.forecast else { return Text("macOS's own estimate, from the last few minutes.") }
        return Self.timeLeftHelp(forecast)
    }

    private static func timeLeftHelp(_ forecast: BatteryForecast) -> Text {
        let time = forecast.timeLeft
        let likely = TimeFormat.clock(time.likely)
        let opening =
            time.range != nil
            ? Text("Most likely about \(likely). Less if you keep going like the last hour or a busy day; more on a quieter one.")
            : Text("About \(likely).")
        let basis =
            forecast.basis == .usualDay
            ? Text("From the pace your Mac is going now, and how the battery usually goes at this time of day.")
            : Text("From the pace your Mac is going now. Once there's a few days of history, it also counts how the battery usually goes at this time of day.")
        guard let session = forecast.session else { return Text("\(opening) \(basis)") }
        let app = Text(
            "With \(session.app.name) open, it also counts how fast the battery usually goes while it runs: your Mac draws about \(PowerFormat.watts(session.macWatts)) then."
        )
        return Text("\(opening) \(basis) \(app)")
    }

    private static func chargingHelp(_ charge: ChargeEstimate) -> Text {
        let there = Text("There around \(clockTime(after: charge.toTarget)).")
        let opening: Text
        if let slows = charge.slowsAt {
            opening = Text(
                "About \(TimeFormat.compact(slows.time)) to \(percent(slows.level)), where charging slows down, then \(TimeFormat.compact(charge.toTarget - slows.time)) more. \(there)"
            )
        } else {
            opening = there
        }
        let curve =
            charge.isLearned
            ? Text("How charging slows down as it fills is learned from this battery's own charges.")
            : Text("How charging slows down as it fills is a typical battery's until it's learned from a few of this one's charges.")
        let pace =
            charge.basis == .macOS ? Text("Paced by macOS's estimate until a few percent have come in.") : Text("Paced by the last few percent.")
        return Text("\(opening) \(curve) \(pace)")
    }

    private var accessibilityValue: Text {
        if let range {
            return Text("Between \(Self.spoken(range.lowerBound)) and \(Self.spoken(range.upperBound))")
        }
        guard let time = snapshot.timeRemaining else { return Text("Calculating") }
        if let gained, isPreviewingQuit { return Text("\(Self.spoken(time)), \(Self.spoken(gained)) more") }
        if let slows = estimate.charge?.slowsAt, snapshot.chargeState == .charging, estimate.replacesTime {
            return Text("\(Self.spoken(time)). \(Self.percent(slows.level)) in \(Self.spoken(slows.time))")
        }
        return Text(Self.spoken(time))
    }

    /// "4 hours, 10 minutes", for VoiceOver.
    private static func spoken(_ seconds: TimeInterval) -> String {
        Duration.seconds((seconds / 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    private static func clockTime(after seconds: TimeInterval) -> String {
        Date().addingTimeInterval(seconds).formatted(date: .omitted, time: .shortened)
    }

    private static func percent(_ value: Int) -> String {
        (Double(value) / 100).formatted(.percent.precision(.fractionLength(0)))
    }
}

/// "Battery Health  Normal · 88% · 564 cycles", under the time.
private struct HealthRow: View {
    let health: BatteryHealth

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Battery Health")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            // Everything if it fits; otherwise the least important parts go first, the cycle count, then the capacity.
            ViewThatFits(in: .horizontal) {
                summary(details(includingCycles: true))
                summary(details(includingCycles: false))
                summary(nil)
            }
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .help(
            "Maximum capacity is how much charge the battery holds compared with when it was new. A charge cycle is using 100% of its capacity, in total, not necessarily all at once."
        )
        .accessibilityElement(children: .combine)
    }

    private func summary(_ details: String?) -> some View {
        HStack(spacing: 6) {
            if health.condition == .serviceRecommended {
                Label("Service Recommended", systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.orange)
                    .fontWeight(.medium)
            }
            if let details, !details.isEmpty {
                Text(details)
                    .monospacedDigit()
            }
        }
        .fixedSize()
    }

    private func details(includingCycles: Bool) -> String {
        var parts: [String] = []
        if health.condition == .normal { parts.append(String(localized: "Normal")) }
        if let capacity = health.maximumCapacity {
            parts.append(capacity.formatted(.percent.precision(.fractionLength(0))))
        }
        if includingCycles, let cycles = health.cycleCount {
            parts.append(String(localized: "\(cycles) cycles"))
        }
        return parts.joined(separator: " · ")
    }
}

/// "Low Power Mode" with a switch, like the one in System Settings.
private struct LowPowerModeRow: View {
    let isOn: Bool
    let isChanging: Bool
    let set: (Bool) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text("Low Power Mode")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if isChanging {
                ProgressView()
                    .controlSize(.mini)
            }
            Toggle("Low Power Mode", isOn: Binding(get: { isOn }, set: { set($0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(isChanging)
        }
        .font(.system(size: 12))
        .help("Reduces energy use, so the battery lasts longer.")
    }
}

/// Running low: offer Low Power Mode, the way the iPhone does at 20%.
private struct LowPowerSuggestion: View {
    let turnOn: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 15))
                .foregroundStyle(.yellow)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Battery is low")
                    .font(.system(size: 12, weight: .semibold))
                Text("Low Power Mode makes it last longer, by reducing energy use.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Turn On Low Power Mode", action: turnOn)
                    .buttonStyle(.link)
                    .font(.system(size: 11, weight: .medium))
            }
            Spacer(minLength: 0)
            DismissButton(action: dismiss)
        }
        .padding(10)
        .background(.yellow.opacity(0.16), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// An app that didn't quit when it was dragged out: say so, and offer to show it.
private struct RefusalNotice: View {
    let refusal: QuitRefusal
    let show: () -> Void
    let forceQuit: () -> Void
    let dismiss: () -> Void
    @State private var isConfirmingForceQuit = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: refusal.icon)
                .resizable()
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(refusal.name) didn't quit")
                    .font(.system(size: 12, weight: .semibold))
                Text(
                    refusal.isApp
                        ? "It may be asking what to do with unsaved changes, or have stopped responding."
                        : "It may be finishing what it was doing, or ignoring the request to stop."
                )
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    if refusal.isApp { Button("Show \(refusal.name)", action: show) }
                    if isConfirmingForceQuit {
                        Button("Force Quit, Losing Unsaved Changes", action: forceQuit)
                            .foregroundStyle(.red)
                            .transition(.opacity)
                    } else {
                        Button("Force Quit…") { withAnimation(.snappy(duration: 0.2)) { isConfirmingForceQuit = true } }
                            .help("Quits it straight away, without asking about unsaved changes.")
                    }
                }
                .buttonStyle(.link)
                .font(.system(size: 11, weight: .medium))
            }
            Spacer(minLength: 0)
            DismissButton(action: dismiss)
        }
        .padding(10)
        .background(.orange.opacity(0.14), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// The small round × that closes a notice.
struct DismissButton: View {
    /// What it dismisses, for VoiceOver: "Dismiss Battery is low".
    var title: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
                .background(.quaternary, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title.map { String(localized: "Dismiss \($0)") } ?? String(localized: "Dismiss"))
    }
}

/// A row that highlights under the pointer, like a menu item.
struct MenuRow: View {
    let title: LocalizedStringKey
    let action: () -> Void
    @State private var isHovered = false

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11)
                .padding(.vertical, 4)
                .contentShape(.rect)
                // The menu highlight: the accent colour with white text, in light and dark alike.
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor)
                        .opacity(isHovered ? 1 : 0)
                )
                .foregroundStyle(isHovered ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// The background check found a new version.
private struct UpdateBanner: View {
    let version: String
    let install: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text("Update available").font(.system(size: 12, weight: .semibold))
                Text("Version \(version) is ready to install.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Install", action: install)
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
        }
        .padding(10)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 10, style: .continuous))
    }
}

/// Explains how to hide Apple's battery icon, so this one replaces it.
private struct ReplaceTip: View {
    let open: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "menubar.rectangle")
                .font(.system(size: 16))
                .foregroundStyle(.tint)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text("Two batteries in your menu bar?")
                    .font(.system(size: 12, weight: .semibold))
                Text("Hide the built-in one: Control Center › Battery › Don't Show in Menu Bar.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Control Center Settings", action: open)
                    .buttonStyle(.link)
                    .font(.system(size: 11, weight: .medium))
            }
            Spacer(minLength: 0)
            DismissButton(action: dismiss)
        }
        .padding(10)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 10, style: .continuous))
    }
}

/// Lays its content out at its natural height, up to `maxHeight`. Past that it offers only `maxHeight`, and the
/// content's scroll view, the one flexible part, takes the cut while the header and footer keep their size.
///
/// A layout rather than a measured `@State` height, so the very first measurement (the one the panel opens at)
/// is already right, with no frame at the wrong size.
private struct PanelHeightLimit: Layout {
    var maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let natural = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: natural.width, height: min(natural.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

/// What tells you the panel scrolls, when it does: soft fades where the content runs under the header or the
/// menu items, and a small chevron button at the bottom that scrolls further down. Each shows only while
/// there's more to see that way, so a panel that fits looks exactly as it would without them.
private struct ScrollAffordances: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.modifier(ScrollAffordancesBody())
        } else {
            content
        }
    }
}

@available(macOS 15.0, *)
private struct ScrollAffordancesBody: ViewModifier {
    private struct Edges: Equatable {
        var top = false
        var bottom = false
    }

    private struct Metrics: Equatable {
        var offset: CGFloat = 0
        var visibleHeight: CGFloat = 0
        var contentHeight: CGFloat = 0
    }

    /// The latest scroll geometry, for the button to scroll from. A plain box rather than state, as it changes
    /// on every frame of a scroll and nothing on screen depends on it directly.
    private final class Latest {
        var metrics = Metrics()
    }

    @State private var edges = Edges()
    @State private var latest = Latest()
    @State private var position = ScrollPosition(edge: .top)

    private static let topFade: CGFloat = 28
    private static let bottomFade: CGFloat = 40

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: Edges.self) { geometry in
                Edges(
                    top: geometry.visibleRect.minY > 1,
                    bottom: geometry.visibleRect.maxY < geometry.contentSize.height - 1)
            } action: { _, new in
                withAnimation(.easeOut(duration: 0.2)) { edges = new }
            }
            .onScrollGeometryChange(for: Metrics.self) { geometry in
                Metrics(
                    offset: geometry.visibleRect.minY, visibleHeight: geometry.visibleRect.height,
                    contentHeight: geometry.contentSize.height)
            } action: { [latest] _, new in
                latest.metrics = new
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(edges.top ? 0 : 1), .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.topFade)
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(edges.bottom ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.bottomFade)
                }
            }
            .overlay(alignment: .bottom) {
                if edges.bottom {
                    ScrollDownButton(action: scrollDown)
                        .padding(.bottom, 6)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
    }

    /// Most of a screenful further, keeping a little of what was at the bottom in view for context.
    private func scrollDown() {
        let metrics = latest.metrics
        let end = max(0, metrics.contentHeight - metrics.visibleHeight)
        let target = min(end, metrics.offset + max(60, metrics.visibleHeight - 80))
        withAnimation(.smooth(duration: 0.45)) { position.scrollTo(y: target) }
    }
}

/// The round chevron that scrolls the panel down, on a material that stays readable over whatever it floats on.
private struct ScrollDownButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .frame(width: 26, height: 26)
                .contentShape(.circle)
                .modifier(RoundMaterial())
                .scaleEffect(isHovered ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(.snappy(duration: 0.18)) { isHovered = hovering } }
        .accessibilityLabel("Scroll Down")
        .help("Scroll Down")
    }
}

private struct RoundMaterial: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: .circle)
            .overlay(Circle().strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }
}
