import BatteryKit
import SwiftUI

/// The panel that opens from the menu bar: the battery, the apps draining
/// it, and a few shortcuts. Laid out like the built-in Battery menu.
struct BatteryPanelView: View {
    let model: AppModel
    let close: () -> Void

    /// The app under the pointer (or being dragged): the time row previews quitting it.
    @State private var focusedApp: AppUsage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 320
    /// The margin of the header, the details and the sections.
    private static let inset: CGFloat = 16
    /// The cards and notices sit a little wider than the rows, like the system's own.
    fileprivate static let cardInset: CGFloat = 10
    /// Every detail row is this tall, the height of the Low Power Mode switch, so they line up evenly.
    private static let rowHeight: CGFloat = 18
    private static let rowSpacing: CGFloat = 4

    private var snapshot: BatterySnapshot { model.battery.snapshot }
    /// Why charging is paused or slow, when there's something to say.
    private var chargingNote: ChargingNote? { model.chargingNote }
    /// The app whose slice was clicked, until its card is closed or it quits.
    private var inspectedApp: AppUsage? { model.usage.inspected }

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
        .animation(.panel, value: snapshot)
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
        .animation(.snappy(duration: 0.3), value: isEditing)
    }

    /// Being rearranged. A Mac without a battery has too little in its panel for that.
    private var isEditing: Bool { model.isEditingPanel && snapshot.hasBattery }

    // MARK: - Header and footer

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(isEditing ? "Edit Panel" : "Battery")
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
            Text(isEditing ? "Drag to rearrange. Switch off what you don't need." : powerSourceDescription)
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

    /// The menu items, always in view at the bottom.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
                .padding(.horizontal, Self.inset)
                .padding(.bottom, 5)

            if isEditing {
                editorButtons
            } else {
                menuItems
            }
        }
    }

    private var menuItems: some View {
        VStack(spacing: 0) {
            if snapshot.hasBattery {
                MenuRow("Edit Panel…") { model.isEditingPanel = true }
            }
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

    private var editorButtons: some View {
        HStack {
            Button("Reset") {
                withAnimation(.snappy(duration: 0.3)) { model.settings.panelLayout = .standard }
            }
            .disabled(model.settings.panelLayout == .standard)
            .help("Shows everything again, in the original order.")
            Spacer()
            Button("Done") { model.isEditingPanel = false }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, Self.inset)
        .padding(.top, 5)
        .padding(.bottom, 12)
    }

    // MARK: - The scrolling content

    /// The gauge, the details and the sections, or the editor: the part that scrolls when the screen is short.
    @ViewBuilder private var scrollingContent: some View {
        if isEditing {
            PanelEditor(settings: model.settings, available: availableItems)
                // The rows have a margin of their own, for the highlight of the one being dragged.
                .padding(.horizontal, Self.cardInset)
                .padding(.top, 12)
                .transition(.opacity)
        } else {
            panelContent
                .transition(.opacity)
        }
    }

    private var panelContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if snapshot.hasBattery {
                ForEach(PanelLayout.blocks(of: shownItems)) { block in
                    if block.hasDivider { sectionDivider }
                    blockContent(block)
                }
            } else {
                Text("This Mac doesn't have a battery.")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Self.inset)
                    .padding(.vertical, 12)
                if model.settings.showsAccessories, hasContent(.accessories) {
                    sectionDivider
                    accessoriesSection
                }
            }

            if let version = model.updater.availableVersion {
                UpdateBanner(version: version) {
                    close()
                    model.updater.installUpdate()
                }
                .padding(.horizontal, Self.cardInset)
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
                .modifier(PanelCardPlacement())
            }
        }
        // The readings rows show them, and a plugged-in Mac needs them to tell why charging is paused.
        .modifier(
            BatteryReadingsRefresh(
                battery: model.battery, isActive: model.isPanelOpen && (showsReadings || snapshot.isPluggedIn)))
    }

    private var showsReadings: Bool { model.settings.isOn(.health) && model.settings.showsBatteryReadings }

    /// What this Mac and the settings allow for, whether or not there's something to show right now: what the editor
    /// lists.
    private var availableItems: Set<PanelItem> {
        var items = Set(PanelItem.allCases)
        if !model.chargeLimit.isSupported { items.remove(.chargeLimit) }
        if !model.lowPowerMode.isSupported { items.remove(.lowPowerMode) }
        items.subtract(model.settings.features.hiddenPanelItems)
        return items
    }

    /// What the panel shows right now, in order. The cards' place is kept with the insights hidden, for the notices
    /// that need an answer (a low battery, an app that didn't quit).
    private var shownItems: [PanelItem] {
        let layout = model.settings.panelLayout
        let off = model.settings.features.hiddenPanelItems
        return layout.order.filter { ((layout.shows($0) && !off.contains($0)) || $0 == .insights) && hasContent($0) }
    }

    /// There's something to show for an item right now. One without is left out before the panel is laid out, so it
    /// leaves no gap or line behind.
    private func hasContent(_ item: PanelItem) -> Bool {
        switch item {
        case .battery, .temperature, .voltage: true
        case .timeLeft: ChargeProgressRow.applies(to: snapshot) || TimeRow.applies(to: snapshot)
        case .charger: model.battery.adapter != nil
        case .health: model.battery.health.map { !$0.isEmpty } ?? false
        case .chargeLimit: model.chargeLimit.isSupported
        case .lowPowerMode: model.lowPowerMode.isSupported
        case .insights: hasNotices
        case .accessories: !model.accessories.accessories.isEmpty
        case .sleep: SleepSection.applies(to: model.sleep)
        case .history: model.settings.recordsHistory
        }
    }

    @ViewBuilder private func blockContent(_ block: PanelLayout.Block) -> some View {
        switch block.items.first {
        case .battery:
            gauge
            inspectorCards
        case .insights: notices
        case .accessories: accessoriesSection
        case .sleep: sleepSection
        case .history: historySection
        default: details(block.items, top: block.hasDivider ? 8 : 6)
        }
    }

    private var gauge: some View {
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
        .animation(.panel, value: Set(model.usage.apps.map(\.id)))
        .padding(.horizontal, Self.inset)
        .padding(.top, 14)
    }

    /// The card under the battery for the slice that was clicked: an app's processes, or Display & System's.
    @ViewBuilder private var inspectorCards: some View {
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
            .modifier(PanelCardPlacement(top: 8))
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
            .modifier(PanelCardPlacement(top: 8))
        }
    }

    /// The details, one rhythm for all of them: a label on the left, its value on the right.
    private func details(_ items: [PanelItem], top: CGFloat) -> some View {
        VStack(spacing: Self.rowSpacing) {
            ForEach(items) { item in
                detailRow(item)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Self.inset)
        .padding(.top, top)
    }

    @ViewBuilder private func detailRow(_ item: PanelItem) -> some View {
        switch item {
        case .timeLeft:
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
        case .charger:
            if let adapter = model.battery.adapter {
                ChargerRow(adapter: adapter, chargerWatts: model.usage.chargerWatts, note: chargingNote)
                    .frame(minHeight: Self.rowHeight)
            }
        case .health:
            if let health = model.battery.health {
                HealthRow(health: health)
                    .frame(minHeight: Self.rowHeight)
            }
        case .chargeLimit:
            ChargeLimitRow(chargeLimit: model.chargeLimit)
                .frame(minHeight: Self.rowHeight)
        case .temperature:
            BatteryReadingsRow(reading: .temperature, battery: model.battery, usesColor: model.settings.usesColor, rowHeight: Self.rowHeight)
        case .voltage:
            BatteryReadingsRow(reading: .electrical, battery: model.battery, usesColor: model.settings.usesColor, rowHeight: Self.rowHeight)
        case .lowPowerMode:
            LowPowerModeRow(isOn: snapshot.isLowPowerModeOn, isChanging: model.lowPowerMode.isChanging) { on in
                setLowPowerMode(on)
            }
            .frame(minHeight: Self.rowHeight)
        case .battery, .insights, .accessories, .sleep, .history:
            EmptyView()
        }
    }

    private var showsInsightCards: Bool { model.settings.isOn(.insights) && model.settings.showsInsights && InsightCards.hasAny(model.insights) }

    private var hasNotices: Bool {
        chargingNote != nil || model.lowPowerMode.suggests(for: snapshot) || showsInsightCards || model.usage.refusal != nil
    }

    /// What there's something to say about: why charging is slow, a low battery, insights, an app that didn't quit.
    @ViewBuilder private var notices: some View {
        if let chargingNote {
            ChargingNoteCard(note: chargingNote)
                .modifier(PanelCardPlacement())
        }

        if model.lowPowerMode.suggests(for: snapshot) {
            LowPowerSuggestion(
                turnOn: { setLowPowerMode(true) },
                dismiss: { withAnimation(.snappy) { model.lowPowerMode.isSuggestionDismissed = true } }
            )
            .modifier(PanelCardPlacement())
        }

        if showsInsightCards {
            InsightCards(insights: model.insights)
                .modifier(PanelCardPlacement())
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
            .padding(.horizontal, Self.cardInset)
            .padding(.top, 10)
            .transition(.asymmetric(insertion: .scale(scale: 0.96, anchor: .top).combined(with: .opacity), removal: .opacity))
        }
    }

    /// Connected accessories with a battery.
    private var accessoriesSection: some View {
        AccessoriesSection(accessories: model.accessories.accessories, monitor: model.accessories)
            .padding(.horizontal, Self.inset)
            .padding(.top, 8)
            .transition(.opacity)
    }

    private var sleepSection: some View {
        SleepSection(sleep: model.sleep, usesColor: model.settings.usesColor, rowHeight: Self.rowHeight)
            .padding(.horizontal, Self.inset)
            .padding(.top, 8)
            .transition(.opacity)
    }

    private var historySection: some View {
        @Bindable var settings = model.settings
        return HistorySection(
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

    /// The line above each section.
    private var sectionDivider: some View {
        Divider()
            .padding(.horizontal, Self.inset)
            .padding(.top, 10)
    }

    // MARK: - Actions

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

/// Where a card or notice sits in the panel's column, and how it comes and goes: a little wider than the rows, and
/// sliding down into place.
private struct PanelCardPlacement: ViewModifier {
    var top: CGFloat = 10

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, BatteryPanelView.cardInset)
            .padding(.top, top)
            .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

extension Animation {
    /// For changes that come by themselves while the panel is open: a slice joining the battery, a new battery level.
    ///
    /// A curve rather than a spring, as it has an end. A spring looks settled long before it is, and the panel is redrawn
    /// for every frame until then: about twice as many.
    static let panel = Animation.timingCurve(0.25, 0.75, 0.25, 1, duration: 0.4)
}
