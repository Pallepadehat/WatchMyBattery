import BatteryKit
import SwiftUI

/// The panel while it's being edited: everything it can show, one line each, to drag into order and switch on or off.
/// Changes apply right away, so Done only goes back to the panel.
struct PanelEditor: View {
    let settings: AppSettings
    /// The items this Mac has, which are the ones listed.
    let available: Set<PanelItem>

    private struct Drag {
        let item: PanelItem
        let startIndex: Int
        var translation: CGFloat = 0
    }

    @State private var drag: Drag?

    private static let rowHeight: CGFloat = 28
    private static let rowInset: CGFloat = 6

    private var listed: [PanelItem] { settings.panelLayout.order.filter(available.contains) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Show", selection: preset) {
                Text("Minimal").tag(PanelLayout.Preset?.some(.minimal))
                Text("Everything").tag(PanelLayout.Preset?.some(.everything))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, Self.rowInset)

            rows
        }
    }

    private var preset: Binding<PanelLayout.Preset?> {
        Binding(
            get: { settings.panelLayout.preset },
            set: { preset in
                guard let preset else { return }
                withAnimation(.snappy(duration: 0.25)) { settings.panelLayout.apply(preset) }
            })
    }

    // MARK: - Rows

    /// Each row is placed by its index rather than stacked, so the one being dragged can follow the pointer exactly
    /// while the others slide out of its way.
    private var rows: some View {
        let listed = listed
        return ZStack(alignment: .topLeading) {
            // In an order that never changes: moving an item only moves its row, which keeps its identity.
            ForEach(PanelItem.allCases.filter(available.contains)) { item in
                let index = listed.firstIndex(of: item) ?? 0
                let isDragged = drag?.item == item
                row(item, index: index, count: listed.count)
                    .background {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(.quaternary)
                            .opacity(isDragged ? 1 : 0)
                    }
                    .offset(y: offset(of: item, at: index, count: listed.count))
                    .animation(isDragged ? nil : .snappy(duration: 0.25), value: index)
                    .zIndex(isDragged ? 1 : 0)
                    .gesture(reorder(item, at: index, count: listed.count))
                    .accessibilitySortPriority(-Double(index))
            }
        }
        .frame(maxWidth: .infinity, minHeight: CGFloat(listed.count) * Self.rowHeight, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .accessibilityElement(children: .contain)
    }

    private func row(_ item: PanelItem, index: Int, count: Int) -> some View {
        let isShown = settings.panelLayout.shows(item)
        return HStack(spacing: 8) {
            SettingIcon(symbol: item.symbol, color: item.color, size: 18)
                .saturation(isShown ? 1 : 0)
                .opacity(isShown ? 1 : 0.5)
            Text(item.title)
                .font(.system(size: 12))
                .foregroundStyle(isShown ? .primary : .secondary)
                .lineLimit(1)
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            Toggle(isOn: isShownBinding(item)) { Text(item.title) }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityActions {
                    if index > 0 { Button("Move Up") { move(item, to: index - 1) } }
                    if index < count - 1 { Button("Move Down") { move(item, to: index + 1) } }
                }
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Self.rowInset)
        .frame(height: Self.rowHeight)
        .contentShape(.rect)
    }

    private func isShownBinding(_ item: PanelItem) -> Binding<Bool> {
        Binding(
            get: { settings.panelLayout.shows(item) },
            set: { on in withAnimation(.snappy(duration: 0.2)) { settings.panelLayout.setShows(item, on) } })
    }

    private func move(_ item: PanelItem, to index: Int) {
        settings.panelLayout.move(item, to: index, among: available)
    }

    // MARK: - Dragging

    private static let space = "panelEditorRows"

    private func offset(of item: PanelItem, at index: Int, count: Int) -> CGFloat {
        guard let drag, drag.item == item else { return CGFloat(index) * Self.rowHeight }
        let y = CGFloat(drag.startIndex) * Self.rowHeight + drag.translation
        return min(max(y, 0), CGFloat(count - 1) * Self.rowHeight)
    }

    private func reorder(_ item: PanelItem, at index: Int, count: Int) -> some Gesture {
        // Measured against the list, as the row itself moves along.
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .onChanged { value in
                var current = drag ?? Drag(item: item, startIndex: index)
                guard current.item == item else { return }
                current.translation = value.translation.height
                drag = current
                let target = min(max(current.startIndex + Int((current.translation / Self.rowHeight).rounded()), 0), count - 1)
                if target != index { move(item, to: target) }
            }
            .onEnded { _ in
                withAnimation(.snappy(duration: 0.25)) { drag = nil }
            }
    }
}

extension PanelItem {
    var title: LocalizedStringResource {
        switch self {
        case .battery: "Battery and Apps"
        case .timeLeft: "Time Left"
        case .charger: "Charger"
        case .health: "Battery Health"
        case .chargeLimit: "Charge Limit"
        case .temperature: "Temperature"
        case .voltage: "Voltage & Current"
        case .lowPowerMode: "Low Power Mode"
        case .insights: "Insights"
        case .accessories: "Accessories"
        case .sleep: "Sleep"
        case .history: "Battery History"
        }
    }

    var symbol: String {
        switch self {
        case .battery: SettingIcon.battery
        case .timeLeft: "clock.fill"
        case .charger: "powerplug.fill"
        case .health: "heart.fill"
        case .chargeLimit: "gauge.with.needle.fill"
        case .temperature: "thermometer.medium"
        case .voltage: "bolt.fill"
        case .lowPowerMode: "leaf.fill"
        case .insights: "lightbulb.fill"
        case .accessories: "airpodspro"
        case .sleep: "moon.zzz.fill"
        case .history: "chart.bar.xaxis"
        }
    }

    var color: Color {
        switch self {
        case .battery, .lowPowerMode: .green
        case .timeLeft: .indigo
        case .charger, .accessories: .gray
        case .health: .pink
        case .chargeLimit: .teal
        case .temperature: .orange
        case .voltage, .history: .blue
        case .insights: .yellow
        case .sleep: .purple
        }
    }
}
