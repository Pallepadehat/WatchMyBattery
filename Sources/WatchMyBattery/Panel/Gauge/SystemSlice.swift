import SwiftUI

/// The slice for what no app accounts for: the display (usually most of it), graphics, Wi‑Fi and Bluetooth, and
/// macOS itself. It can't be quit, so it can't be dragged; turning the brightness down is what shrinks it.
struct SystemSlice: View {
    let costDescription: String
    let hide: (() -> Void)?
    let isInspected: Bool
    let inspect: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.gray.opacity(colorScheme == .dark ? 0.5 : 0.38))
                .overlay(.white.opacity(isHovered || isInspected ? 0.14 : 0))
            // System Settings' own Displays icon, like the real icons the apps' slices have.
            Image(nsImage: SystemIcons.displays)
                .resizable()
                .interpolation(.high)
                .frame(width: 24, height: 24)
                .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                .scaleEffect(isHovered ? 1.12 : 1)
        }
        .animation(.snappy(duration: 0.2), value: isHovered)
        .onHover { isHovered = $0 }
        .onTapGesture(perform: inspect)
        .overlay(alignment: .leading) {
            Rectangle().fill(.black.opacity(0.15)).frame(width: 1)
        }
        .contentShape(.rect)
        .contextMenu {
            Button("Show What's in It") { inspect() }
            Button("Displays Settings…") { SystemSettings.open(.displays) }
            if let hide {
                Divider()
                Button("Don't Show Display & System in the Battery") { hide() }
            }
        }
        .help("Display & System: the screen, Wi‑Fi, memory and the parts of macOS with no slice of their own. Click to see what's in it.")
        .accessibilityElement()
        .accessibilityLabel("Display and system")
        .accessibilityValue(costDescription)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { inspect() }
    }
}
