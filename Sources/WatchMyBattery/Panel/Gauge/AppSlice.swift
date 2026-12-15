import AppKit
import SwiftUI

/// One app's slice: its colour, its icon, and the drag that quits it.
struct AppSlice: View {
    let app: AppUsage
    /// Its width, for whether a program's name fits in it.
    let width: CGFloat
    let costDescription: String
    let isDragged: Bool
    let isKeyboardFocused: Bool
    /// Its processes are listed under the battery.
    let isInspected: Bool
    @Binding var focusedApp: AppUsage?
    @Binding var draggedApp: AppUsage.ID?
    let quit: (AppUsage) -> Void
    let inspect: (AppUsage) -> Void
    let exclude: ((AppUsage) -> Void)?

    @State private var isHovered = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(app.tint)
                .overlay(.white.opacity(isHovered && !isDragged ? 0.16 : 0))
                .opacity(isDragged ? 0.25 : 1)

            glyph
                .scaleEffect(isHovered || isKeyboardFocused ? 1.12 : 1)
                .opacity(isDragged ? 0 : 1)
        }
        // The keyboard focus ring, drawn inside the slice so the pill's rounded clip doesn't cut it off.
        // Selected: its processes are listed below, so it keeps the hover's lift.
        .overlay {
            if isInspected && !isKeyboardFocused && !isHovered {
                Rectangle().fill(.white.opacity(0.16)).transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.2), value: isInspected)
        .overlay {
            if isKeyboardFocused {
                Rectangle()
                    .strokeBorder(Color.accentColor, lineWidth: 2.5)
                    .overlay { Rectangle().strokeBorder(.white.opacity(0.7), lineWidth: 1).padding(2.5) }
            }
        }
        .animation(.snappy(duration: 0.18), value: isKeyboardFocused)
        .overlay(alignment: .leading) {
            Rectangle().fill(.black.opacity(0.15)).frame(width: 1)
        }
        .contentShape(.rect)
        .onHover { hovering in
            withAnimation(.snappy(duration: 0.18)) { isHovered = hovering }
            if hovering {
                focusedApp = app
                NSCursor.openHand.set()
            } else {
                if focusedApp?.id == app.id && draggedApp != app.id { focusedApp = nil }
                if draggedApp == nil { NSCursor.arrow.set() }
            }
        }
        .gesture(dragToQuit, isEnabled: app.canQuit)
        .simultaneousGesture(TapGesture().onEnded { inspect(app) })
        .contextMenu {
            Button("Show Processes") { inspect(app) }
            if app.canQuit {
                Divider()
                Button("Quit \(app.name)") { quit(app) }
            }
            if app.isApp {
                Button("Show \(app.name)") {
                    NSRunningApplication(processIdentifier: app.id)?.activate()
                }
            }
            if let exclude {
                Divider()
                Button("Don't Show \(app.name) in the Battery") { exclude(app) }
            }
        }
        .help(app.name)
        .accessibilityElement()
        .accessibilityLabel(app.name)
        .accessibilityValue(costDescription)
        .accessibilityHint("Click to see its processes. Drag out of the panel, or press Delete, to quit")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Quit \(app.name)") { if app.canQuit { quit(app) } }
        .accessibilityAction(named: "Show \(app.name)") { NSRunningApplication(processIdentifier: app.id)?.activate() }
        .accessibilityAction(named: "Show Processes") { inspect(app) }
    }

    /// Its icon, never its name: icons read at a glance in a slice this narrow. A command run in a terminal has the
    /// icon of the app it runs in (Ghostty, Visual Studio Code), with a small terminal badge, as Finder badges an alias.
    private var glyph: some View {
        Image(nsImage: app.icon)
            .resizable()
            .interpolation(.high)
            .frame(width: 24, height: 24)
            .overlay(alignment: .bottomTrailing) {
                if app.isCommand { TerminalBadge().offset(x: 4, y: 4) }
            }
    }

    /// Starts the drag; `DragToQuitController` follows it from there and reports how it ended.
    private var dragToQuit: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { _ in
                let controller = DragToQuitController.shared
                guard !controller.isDragging, draggedApp == nil else { return }
                let panelFrame = NSApp.windows.lazy.compactMap { $0 as? BatteryPanel }.first?.cardFrame ?? .zero
                let app = app
                controller.begin(app, at: NSEvent.mouseLocation, panelFrame: panelFrame) { quits in
                    NSCursor.arrow.set()
                    if quits { quit(app) }
                    withAnimation(.snappy(duration: 0.25).delay(quits ? 0 : 0.18)) { draggedApp = nil }
                    focusedApp = nil
                }
                NSCursor.closedHand.set()
                withAnimation(.snappy(duration: 0.2)) { draggedApp = app.id }
                focusedApp = app
            }
    }
}

/// A tiny terminal window, for a command's slice: a dark rounded square with a prompt, like Terminal's icon.
struct TerminalBadge: View {
    var size: CGFloat = 13

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(Color(white: 0.12))
            .overlay {
                Image(systemName: "chevron.right")
                    .font(.system(size: size * 0.46, weight: .heavy))
                    .foregroundStyle(.white)
                    .offset(x: -size * 0.12)
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(.white.opacity(0.85), lineWidth: 1)
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
            .accessibilityHidden(true)
    }
}
