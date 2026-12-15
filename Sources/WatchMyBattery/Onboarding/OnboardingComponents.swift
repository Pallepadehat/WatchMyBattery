import SwiftUI

// The building blocks of the welcome tour's steps, shared with What's New, so both read as one design.

/// A step's card: a rounded group, like a Settings section.
struct OnboardingCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 1))
        .padding(.horizontal, 32)
    }
}

/// A row with an icon, a title and a line about it, and a control at the end.
struct OnboardingRow<Control: View>: View {
    let title: Text
    let detail: Text
    let symbol: String
    let color: Color
    let control: Control

    init(
        title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String, color: Color = OnboardingView.tint,
        @ViewBuilder control: () -> Control
    ) {
        self.init(title: Text(title), detail: Text(detail), symbol: symbol, color: color, control: control)
    }

    init(title: Text, detail: Text, symbol: String, color: Color = OnboardingView.tint, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.color = color
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SettingIcon(symbol: symbol, color: color, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                title
                    .font(.system(size: 13, weight: .medium))
                detail
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control
        }
    }
}

/// A switch in an ``OnboardingRow``.
struct OnboardingToggle: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String
    var color: Color = OnboardingView.tint
    @Binding var isOn: Bool

    var body: some View {
        OnboardingRow(title: title, detail: detail, symbol: symbol, color: color) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(OnboardingView.tint)
        }
    }
}
