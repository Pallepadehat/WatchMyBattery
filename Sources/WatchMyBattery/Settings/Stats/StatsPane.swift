import SwiftUI

/// Settings › Stats' tabs: everything WatchMyBattery has measured, in one place.
enum StatsTab: String, CaseIterable, Identifiable {
    case usage, charging, health, sleep

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .usage: "Usage"
        case .charging: "Charging"
        case .health: "Health"
        case .sleep: "Sleep"
        }
    }

    var symbol: String {
        switch self {
        case .usage: "chart.bar.fill"
        case .charging: "bolt.fill"
        case .health: "heart.fill"
        case .sleep: "moon.zzz.fill"
        }
    }

    var color: Color {
        switch self {
        case .usage: .blue
        case .charging: .green
        case .health: .pink
        case .sleep: .purple
        }
    }
}

/// Settings › Stats: the battery's use and the apps behind it, its time on the charger, its health, and its sleeps,
/// a tab each, so it's all in one place rather than a pane apiece.
struct StatsPane: View {
    let model: AppModel

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            StatsTabBar(selection: $model.statsTab)
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 2)
            Group {
                switch model.statsTab {
                case .usage: HistoryPane(model: model)
                case .charging: ChargingStats(model: model)
                case .health: VitalsPane(model: model)
                case .sleep: SleepStats(model: model)
                }
            }
            .frame(maxHeight: .infinity)
            .id(model.statsTab)
            .transition(.opacity)
        }
        // The forms' own grouped background, under the tabs too, so they sit on one surface.
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// The four tabs as tiles, each with its own colour, the chosen one lifted onto a card that slides between them.
private struct StatsTabBar: View {
    @Binding var selection: StatsTab
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(StatsTab.allCases) { tab in
                StatsTabButton(tab: tab, isSelected: tab == selection, namespace: namespace) {
                    withAnimation(.snappy(duration: 0.3)) { selection = tab }
                }
            }
        }
        .padding(4)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Stats")
    }
}

/// One tab: its coloured tile and its name, brighter when hovered or chosen.
private struct StatsTabButton: View {
    let tab: StatsTab
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(tab.color.gradient, in: .rect(cornerRadius: 6, style: .continuous))
                    .opacity(isSelected || isHovered ? 1 : 0.75)
                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(.background)
                        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                        .matchedGeometryEffect(id: "selection", in: namespace)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}
