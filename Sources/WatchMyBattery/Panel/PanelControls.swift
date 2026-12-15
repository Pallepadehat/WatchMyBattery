import SwiftUI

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
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor)
                        .opacity(isHovered ? 1 : 0)
                }
                .foregroundStyle(isHovered ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
