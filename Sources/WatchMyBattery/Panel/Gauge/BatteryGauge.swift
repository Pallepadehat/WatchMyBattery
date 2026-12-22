import BatteryKit
import SwiftUI

/// The big battery in the panel.
///
/// The pill is the battery time you have: the white part is the time left
/// with everything running, and each coloured slice after it is the time an
/// app is costing you, with that cost written underneath. Quit an app and its
/// slice turns back into white time. Drag a slice out of the panel to quit
/// that app.
struct BatteryGauge: View {
    let snapshot: BatterySnapshot
    let apps: [AppUsage]
    let estimates: Estimates
    let centerLabel: CenterLabel
    let usesColor: Bool
    /// Play the charging animation (the setting is on, the panel is open, and it's charging).
    let animatesCharging: Bool
    /// How a held battery moves: with a heartbeat, or breathing (still water breathes here, as the panel has no liquid).
    var holdingMotion: HoldingMotionStyle = .breathing
    @Binding var focusedApp: AppUsage?
    /// Quits right away (asking first only if the user wants that): a drag out of the panel.
    let quit: (AppUsage) -> Void
    /// Always asks first: ⌫ on a slice, where a stray key press shouldn't cost unsaved work.
    let confirmQuit: (AppUsage) -> Void
    /// Never give this app a slice again.
    let exclude: ((AppUsage) -> Void)?
    /// The power no app accounts for (display, graphics, radios, macOS), for a slice of its own; `nil` for none.
    var systemWatts: Double? = nil
    /// Never give Display & System a slice again (it can be turned back on in Settings › Panel).
    var hideSystem: (() -> Void)? = nil
    /// The app whose processes are listed under the battery.
    var inspectedApp: pid_t? = nil
    /// Click on a slice: list its processes (or stop listing them).
    var inspect: (AppUsage) -> Void = { _ in }
    /// Display & System's card is open.
    var isSystemInspected = false
    /// Click on Display & System: show what's in it (or stop).
    var inspectSystem: () -> Void = {}

    @State private var draggedApp: AppUsage.ID?
    /// The slice with focus (Tab moves between slices).
    @FocusState private var focusedSlice: AppUsage.ID?
    /// The focused slice, but only once the keyboard put it there. SwiftUI
    /// focuses the first slice by itself when the panel opens, which shouldn't
    /// draw a ring, preview anything, or let ⌫ quit that app.
    @State private var keyboardSlice: AppUsage.ID?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 72
    /// Rounded like the menu bar icon, leaving a flat end for the terminal.
    private static let cornerRadius: CGFloat = 22
    private static let terminalSize = CGSize(width: 6, height: 26)
    private static let terminalGap: CGFloat = 2
    private static let labelHeight: CGFloat = 14
    /// Room "4:50" needs in the white part.
    private static let labelWidth: CGFloat = 84
    private static let minimumSliceWidth: CGFloat = 36
    /// Less than this and it isn't worth a slice: the display is off, or the reading hasn't settled.
    private static let minimumSystemWatts = 0.3

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: Self.terminalGap) {
                GeometryReader { geometry in
                    let layout = layout(width: geometry.size.width)
                    pill(layout)
                        .overlay(alignment: .topLeading) {
                            costLabels(layout)
                                .offset(y: Self.height + 6)
                        }
                }
                .frame(height: Self.height)

                // The terminal: a half-round nub right against the body, as in the menu bar icon.
                UnevenRoundedRectangle(
                    bottomTrailingRadius: Self.terminalSize.width, topTrailingRadius: Self.terminalSize.width,
                    style: .continuous
                )
                .fill(colorScheme == .dark ? Color.white.opacity(0.5) : Color.black.opacity(0.28))
                .frame(width: Self.terminalSize.width, height: Self.terminalSize.height)
            }
            Color.clear.frame(height: Self.labelHeight)
        }
        .accessibilityElement(children: .contain)
        .onChange(of: focusedSlice) { old, new in
            let fromKeyboard = NSApp.currentEvent?.type == .keyDown
            keyboardSlice = fromKeyboard ? new : nil
            // Keyboard focus previews the time quitting would give back, like hovering does.
            if fromKeyboard, let new, let app = apps.first(where: { $0.id == new }) {
                focusedApp = app
            } else if let old, focusedApp?.id == old, draggedApp == nil {
                focusedApp = nil
            }
        }
    }

    // MARK: - Layout

    /// A slice of the pill: an app's, or the one for display and system.
    private struct Piece: Identifiable {
        enum Kind {
            case app(AppUsage)
            case system(watts: Double)
        }

        let kind: Kind
        let offset: CGFloat
        let width: CGFloat

        var id: String {
            switch kind {
            case .app(let app): "app-\(app.id)"
            case .system: "system"
            }
        }
    }

    private struct Layout {
        let baseWidth: CGFloat
        let pieces: [Piece]
    }

    /// Each app's share of the pill: its cost out of all the time there'd be
    /// without it. On the adapter, where time doesn't apply, its share of the power draw.
    ///
    /// Display and system come last, at the end of the battery: what's left once every app has had its share. The
    /// apps come first for room too, as they're what you can do something about; display and system get what's
    /// left, if that's enough for a slice.
    private func layout(width: CGFloat) -> Layout {
        let system = systemWatts.flatMap { $0 >= Self.minimumSystemWatts ? $0 : nil }
        let watts = apps.map(\.watts) + (system.map { [$0] } ?? [])
        let shares = estimates.sliceShares(forAppsDrawing: watts)
        let layout = GaugeLayout(
            width: width, level: 1, shares: shares, minimumSliceWidth: Self.minimumSliceWidth, labelWidth: Self.labelWidth)
        let appWidths = Array(layout.sliceWidths.prefix(apps.count))
        var systemWidth: CGFloat?
        if system != nil {
            if layout.sliceWidths.count > apps.count {
                systemWidth = layout.sliceWidths.last
            } else if appWidths.count == apps.count {
                // Didn't fit at its full share: take the room that's left, if there's enough for a slice.
                let room = width - Self.labelWidth - appWidths.reduce(0, +)
                if room >= Self.minimumSliceWidth { systemWidth = room }
            }
        }
        let used = appWidths.reduce(0, +) + (systemWidth ?? 0)
        let baseWidth = max(width - used, 0)
        var pieces: [Piece] = []
        var offset = baseWidth
        for (app, width) in zip(apps, appWidths) {
            pieces.append(Piece(kind: .app(app), offset: offset, width: width))
            offset += width
        }
        if let system, let systemWidth {
            pieces.append(Piece(kind: .system(watts: system), offset: offset, width: systemWidth))
        }
        return Layout(baseWidth: baseWidth, pieces: pieces)
    }

    // MARK: - The pill

    private func pill(_ layout: Layout) -> some View {
        HStack(spacing: 0) {
            ZStack {
                Rectangle().fill(baseFill)
                if motion == .charging {
                    ChargingWave(color: waveColor, brightens: baseFill != .white)
                        .transition(.opacity)
                }
                centerText
            }
            .chargingAnimation(motion)
            .frame(width: layout.baseWidth)

            let visible: [AppUsage] = layout.pieces.compactMap {
                if case .app(let app) = $0.kind { app } else { nil }
            }
            ForEach(layout.pieces) { piece in
                switch piece.kind {
                case .app(let app):
                    appSlice(app, width: piece.width, visible: visible)
                case .system(let watts):
                    SystemSlice(
                        costDescription: costDescription(forWatts: watts), hide: hideSystem, isInspected: isSystemInspected, inspect: inspectSystem
                    )
                    .frame(width: piece.width)
                    .transition(.opacity)
                }
            }
        }
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
    }

    private func appSlice(_ app: AppUsage, width: CGFloat, visible: [AppUsage]) -> some View {
        AppSlice(
            app: app,
            costDescription: costDescription(forWatts: app.watts),
            isDragged: draggedApp == app.id,
            isKeyboardFocused: keyboardSlice == app.id,
            isInspected: inspectedApp == app.id,
            focusedApp: $focusedApp,
            draggedApp: $draggedApp,
            quit: quit,
            inspect: inspect,
            exclude: app.bundleIdentifier == nil ? nil : exclude
        )
        .frame(width: width)
        .focusable()
        .focusEffectDisabled()
        .focused($focusedSlice, equals: app.id)
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard keyboardSlice == app.id, app.canQuit else { return .ignored }
            confirmQuit(app)
            return .handled
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            guard let index = visible.firstIndex(where: { $0.id == app.id }) else { return .ignored }
            let next = press.key == .leftArrow ? index - 1 : index + 1
            guard visible.indices.contains(next) else { return .ignored }
            focusedSlice = visible[next].id
            keyboardSlice = visible[next].id
            return .handled
        }
        .onKeyPress(keys: [.return, .space]) { _ in
            guard keyboardSlice == app.id else { return .ignored }
            inspect(app)
            return .handled
        }
        .transition(.asymmetric(insertion: .opacity, removal: .scale(scale: 0.2, anchor: .leading).combined(with: .opacity)))
    }

    /// Like the menu bar's: a wave while charging, a slow breath while plugged in and holding the charge, and nothing
    /// in Low Power Mode, where every bit of energy counts.
    private var motion: ChargingMotion? {
        guard animatesCharging, !reduceMotion, !snapshot.isLowPowerModeOn else { return nil }
        switch snapshot.chargeState {
        case .charging: return .charging
        case .notCharging: return holdingMotion == .heartbeat ? .heartbeat : .breathing
        case .charged, .discharging: return nil
        }
    }

    /// White light on a dark or green battery; a green wave on a white one, where white light wouldn't show.
    private var waveColor: Color {
        baseFill == .white ? ChargeTrack.green : .white
    }

    /// Like the menu bar icon: white on dark, near-black on light. Green while
    /// charging and red when low, if colours are on.
    private var baseFill: Color {
        if usesColor {
            switch snapshot.chargeState {
            case .charging: return ChargeTrack.green
            case .discharging where snapshot.percentage <= BatteryIcon.lowPercentage: return Color(red: 0.95, green: 0.27, blue: 0.23)
            default: break
            }
        }
        return colorScheme == .dark ? .white : Color(white: 0.12)
    }

    /// The label is dark only on the white fill of dark mode.
    private var labelColor: Color {
        baseFill == .white ? Color.black.opacity(0.85) : .white
    }

    private var centerText: some View {
        HStack(spacing: 4) {
            if snapshot.isCharging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 18, weight: .bold))
                    .modifier(ChargingGlow(color: baseFill == .white ? waveColor : .white))
            } else if snapshot.chargeState == .notCharging {
                Image(systemName: "powerplug.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .modifier(HeldGlyph())
            }
            Text(centerString)
                .font(.system(size: 24, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .foregroundStyle(labelColor)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 8)
    }

    private var centerString: String {
        let percentage = PercentFormat.share(snapshot.level)
        guard centerLabel == .timeRemaining else { return percentage }
        switch snapshot.chargeState {
        case .discharging, .charging:
            return snapshot.timeRemaining.map(TimeFormat.clock) ?? percentage
        case .charged, .notCharging:
            return percentage
        }
    }

    // MARK: - Costs under the slices

    private func costLabels(_ layout: Layout) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.pieces) { piece in
                Group {
                    switch piece.kind {
                    case .app(let app):
                        Text(costText(forWatts: app.watts))
                            .foregroundStyle(focusedApp?.id == app.id || inspectedApp == app.id ? .primary : .secondary)
                            .opacity(draggedApp == app.id ? 0 : 1)
                    case .system(let watts):
                        Text(costText(forWatts: watts))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                // It moves with its slice, but a new cost doesn't fade in: that draws the text again for every frame.
                .contentTransition(.identity)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: piece.width)
                .offset(x: piece.offset)
            }
        }
        .allowsHitTesting(false)
    }

    /// What VoiceOver reads for a slice: "costs 48 minutes", or its power draw on the adapter.
    private func costDescription(forWatts watts: Double) -> String {
        if estimates.appliesToTime {
            let cost = estimates.timeGained(byQuitting: watts)
            guard cost >= 60 else { return String(localized: "costs less than a minute") }
            let formatter = cost >= 3600 ? Self.hoursAndMinutes : Self.minutes
            return String(localized: "costs \(formatter.string(from: (cost / 60).rounded() * 60) ?? "")")
        }
        let formatted = watts.formatted(.number.precision(.fractionLength(1)))
        return String(localized: "uses \(formatted) watts")
    }

    /// "1 hour, 5 minutes" and "48 minutes", made once rather than for every slice each time the gauge redraws.
    private static let hoursAndMinutes = durationFormatter(units: [.hour, .minute])
    private static let minutes = durationFormatter(units: [.minute])

    private static func durationFormatter(units: NSCalendar.Unit) -> DateComponentsFormatter {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = units
        return formatter
    }

    private func costText(forWatts watts: Double) -> String {
        if estimates.appliesToTime {
            let cost = estimates.timeGained(byQuitting: watts)
            return cost >= 60 ? TimeFormat.cost(cost) : "<1m"
        }
        return AppDetailCard.watts(watts)
    }
}
