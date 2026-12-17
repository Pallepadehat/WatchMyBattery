import SwiftUI

// The pieces Settings › Stats' tabs share.

/// A friendly empty tab: a big symbol, what will show here, and sometimes a button to get it going.
struct StatsEmptyState<Actions: View>: View {
    let symbol: String
    let color: Color
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let actions: Actions

    init(
        symbol: String, color: Color, title: LocalizedStringKey, message: LocalizedStringKey, @ViewBuilder actions: () -> Actions
    ) {
        self.symbol = symbol
        self.color = color
        self.title = title
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(color.gradient, in: .circle)
                .shadow(color: color.opacity(0.35), radius: 8, y: 3)
                .padding(.bottom, 4)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
            actions
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }
}

extension StatsEmptyState where Actions == EmptyView {
    init(symbol: String, color: Color, title: LocalizedStringKey, message: LocalizedStringKey) {
        self.init(symbol: symbol, color: color, title: title, message: message) { EmptyView() }
    }
}

/// What a tab shows while the history is off: what it would show, and the switch.
struct HistoryOffSection: View {
    let model: AppModel

    var body: some View {
        Section {
            StatsEmptyState(
                symbol: "chart.xyaxis.line", color: .pink, title: "Turn On the History",
                message: "Keep the battery's level, the apps that used it, its charging and its health, hour by hour. It stays on this Mac."
            ) {
                Button("Turn On History") { model.settings.recordsHistory = true }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

/// "‹ All Apps": the way back from a page within a tab to its list, also on ⌘[.
struct StatsBackButton: View {
    let title: LocalizedStringKey
    let help: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
            }
        }
        .buttonStyle(.link)
        .keyboardShortcut("[", modifiers: .command)
        .help(help)
    }
}

/// A section's footer, in the size the tabs use.
struct StatsFootnote: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}

/// A program's icon, its name over a bar, and a figure: a row of a ranking that doesn't open anything.
struct IconBarRow<Value: View>: View {
    let icon: NSImage
    let tint: Color
    let name: String
    var caption: String?
    /// Marks the caption as something to look at.
    var isWarning = false
    let fraction: Double
    @ViewBuilder let value: Value

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    value
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .layoutPriority(1)
                }
                ShareBar(fraction: fraction, tint: tint)
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(isWarning ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
