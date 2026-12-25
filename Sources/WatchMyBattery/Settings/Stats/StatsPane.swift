import BatteryKit
import SwiftUI

/// Settings › Stats' tabs: everything WatchMyBattery has measured, in one place.
enum StatsTab: String, CaseIterable, Identifiable {
    case usage, charging, health, sleep, background

    var id: Self { self }

    /// Whether there's anything to show in it: Charging and Background are made from the history.
    func isShown(with features: FeatureSet) -> Bool {
        switch self {
        case .usage: features.isOn(.history)
        case .charging: features.isOn(.charging) && features.isOn(.history)
        case .health: features.isOn(.health)
        case .sleep: features.isOn(.sleep)
        case .background: features.isOn(.sleep) && features.isOn(.history)
        }
    }

    static func shown(with features: FeatureSet) -> [StatsTab] { allCases.filter { $0.isShown(with: features) } }

    var title: LocalizedStringKey {
        switch self {
        case .usage: "Usage"
        case .charging: "Charging"
        case .health: "Health"
        case .sleep: "Sleep"
        case .background: "Background"
        }
    }

    var symbol: String {
        switch self {
        case .usage: "chart.bar.fill"
        case .charging: "bolt.fill"
        case .health: "heart.fill"
        case .sleep: "moon.zzz.fill"
        case .background: "gearshape.2.fill"
        }
    }

    var color: Color {
        switch self {
        case .usage: .blue
        case .charging: .green
        case .health: .pink
        case .sleep: .purple
        case .background: .teal
        }
    }
}

/// Settings › Stats: the battery's use and the apps behind it, its time on the charger, its health, its sleeps,
/// and what uses it in the background, a tab each, so it's all in one place rather than a pane apiece.
struct StatsPane: View {
    let model: AppModel

    var body: some View {
        let tabs = StatsTab.shown(with: model.settings.features)
        let tab = tabs.contains(model.statsTab) ? model.statsTab : tabs.first ?? .usage
        VStack(spacing: 0) {
            // One tab alone has nothing to switch to.
            if tabs.count > 1 {
                StatsTabBar(tabs: tabs, selection: Binding(get: { tab }, set: { model.statsTab = $0 }))
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 2)
            }
            Group {
                switch tab {
                case .usage: HistoryPane(model: model)
                case .charging: ChargingStats(model: model)
                case .health: VitalsPane(model: model)
                case .sleep: SleepStats(model: model)
                case .background: BackgroundStats(model: model)
                }
            }
            .frame(maxHeight: .infinity)
            .id(tab)
            .transition(.opacity)
        }
        // The forms' own grouped background, under the tabs too, so they sit on one surface.
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// The tabs as tiles, each with its own colour, the chosen one lifted onto a card that slides between them.
private struct StatsTabBar: View {
    let tabs: [StatsTab]
    @Binding var selection: StatsTab
    @Namespace private var namespace

    var body: some View {
        // Each tab is as wide as its name, with the room left over shared between them: equal widths left
        // "Background" touching the edges of its card.
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                if tab != tabs.first { Spacer(minLength: 0) }
                StatsTabButton(tab: tab, isSelected: tab == selection, namespace: namespace) {
                    withAnimation(.snappy(duration: 0.3)) { selection = tab }
                }
            }
        }
        // A few tabs stay together in the middle rather than drifting to the edges.
        .fixedSize(horizontal: tabs.count < 4, vertical: false)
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
            HStack(spacing: 6) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(tab.color.gradient, in: .rect(cornerRadius: 6, style: .continuous))
                    .opacity(isSelected || isHovered ? 1 : 0.75)
                Text(tab.title)
                    .lineLimit(1)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .fixedSize()
            .padding(.horizontal, 11)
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
