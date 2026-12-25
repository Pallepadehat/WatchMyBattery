import BatteryKit
import SwiftUI

/// The panes of Settings, in the sidebar: Stats first, where everything WatchMyBattery has measured is, then the
/// settings, in groups like System Settings'.
enum SettingsPane: String, CaseIterable, Identifiable {
    case stats, general, features, menuBar, panel, charging, accessories, notifications, rules, updates, about

    var id: Self { self }

    /// The sidebar's groups, in order.
    static let groups: [[SettingsPane]] = [
        [.stats], [.general, .features, .menuBar, .panel], [.charging, .accessories], [.notifications, .rules], [.updates, .about],
    ]

    var title: String {
        switch self {
        case .stats: String(localized: "Stats")
        case .general: String(localized: "General")
        case .features: String(localized: "Features")
        case .menuBar: String(localized: "Menu Bar")
        case .panel: String(localized: "Panel")
        case .charging: String(localized: "Charging")
        case .accessories: String(localized: "Accessories")
        case .notifications: String(localized: "Notifications")
        case .rules: String(localized: "Rules")
        case .updates: String(localized: "Updates")
        case .about: String(localized: "About")
        }
    }

    var symbol: String {
        switch self {
        case .stats: "chart.bar.xaxis"
        case .general: "gearshape.fill"
        case .features: "switch.2"
        case .menuBar: "rectangle.topthird.inset.filled"
        case .panel: SettingIcon.battery
        case .charging: "powerplug.fill"
        case .accessories: "airpodspro"
        case .notifications: "bell.fill"
        case .rules: "wand.and.stars"
        case .updates: "arrow.triangle.2.circlepath"
        case .about: "info"
        }
    }

    var color: Color {
        switch self {
        case .stats: .pink
        case .general: .gray
        case .features: .purple
        case .menuBar: .blue
        case .panel: .green
        case .charging: Color(red: 0.2, green: 0.74, blue: 0.62)
        case .accessories: .cyan
        case .notifications: .red
        case .rules: RulesPane.color
        case .updates: .indigo
        case .about: .orange
        }
    }

    /// Whether it's in the sidebar: not when it's all about a feature that's off.
    func isShown(with features: FeatureSet) -> Bool {
        switch self {
        case .stats: !StatsTab.shown(with: features).isEmpty
        case .charging: features.isOn(.charging)
        case .accessories: features.isOn(.accessories)
        case .rules: features.isOn(.rules)
        case .general, .features, .menuBar, .panel, .notifications, .updates, .about: true
        }
    }

    /// A pane by name, for `watchmybattery://settings/<name>` and `--settings-pane`, including the names panes had
    /// before 0.5.1 put History, Battery Health and Sleep in Stats.
    static func named(_ name: String?) -> (pane: SettingsPane, tab: StatsTab?)? {
        guard let name else { return nil }
        if let pane = SettingsPane(rawValue: name) { return (pane, nil) }
        if let tab = StatsTab(rawValue: name) { return (.stats, tab) }
        switch name {
        case "history": return (.stats, .usage)
        case "vitals": return (.stats, .health)
        default: return nil
        }
    }
}

/// Settings, laid out like System Settings: a sidebar of panes in groups, each a short grouped form.
struct SettingsView: View {
    let model: AppModel

    var body: some View {
        let features = model.settings.features
        NavigationSplitView {
            List(selection: Binding(get: { shownPane }, set: { model.settingsPane = $0 })) {
                ForEach(groups(with: features), id: \.first) { group in
                    Section {
                        ForEach(group) { pane in
                            HStack(spacing: 8) {
                                SettingIcon(symbol: pane.symbol, color: pane.color, size: 22)
                                Text(pane.title)
                            }
                            .padding(.vertical, 2)
                            .tag(pane)
                        }
                    }
                }
            }
            // One width, like System Settings' sidebar: dragging it wider only squeezed the pane, and the window can't
            // grow to make up for it. Wide enough for the longest name ("Notifikationer" in Danish).
            .navigationSplitViewColumnWidth(Self.sidebarWidth)
            // SwiftUI's fixed width can still be dragged; the split view's own limits can't.
            .background(FixedSidebarWidth(width: Self.sidebarWidth))
            .toolbar(removing: .sidebarToggle)
            .animation(.snappy, value: features)
        } detail: {
            let pane = shownPane
            Group {
                switch pane {
                case .stats: StatsPane(model: model)
                case .general: GeneralPane(model: model)
                case .features: FeaturesPane(model: model)
                case .menuBar: MenuBarPane(model: model)
                case .panel: PanelPane(model: model)
                case .charging: ChargingPane(model: model)
                case .accessories: AccessoriesPane(model: model)
                case .notifications: NotificationsPane(model: model)
                case .rules: RulesPane(model: model)
                case .updates: UpdatesPane(model: model)
                case .about: AboutPane(model: model)
                }
            }
            .formStyle(.grouped)
            // Room under the last section, so it doesn't sit on the window's bottom edge.
            .contentMargins(.bottom, 24, for: .scrollContent)
            .navigationTitle(pane.title)
            // The title bar names the pane, as in System Settings.
            .background(WindowTitle(title: pane.title))
        }
        .frame(width: Self.size.width)
        .frame(minHeight: Self.size.height, maxHeight: .infinity)
    }

    /// The pane chosen, or Features when it belongs to one that's off.
    private var shownPane: SettingsPane {
        let pane = model.settingsPane ?? .general
        return pane.isShown(with: model.settings.features) ? pane : .features
    }

    private func groups(with features: FeatureSet) -> [[SettingsPane]] {
        SettingsPane.groups.map { $0.filter { $0.isShown(with: features) } }.filter { !$0.isEmpty }
    }

    /// The window's one size: wide enough for a row and its subtitle, and for Stats' charts, tall enough for most
    /// panes without scrolling.
    static let size = CGSize(width: 760, height: 600)
    static let sidebarWidth: CGFloat = 215
}

/// Holds the sidebar at one width, as System Settings does: finds the split view the sidebar is in and gives its item
/// the same minimum and maximum, so the divider can't be dragged.
private struct FixedSidebarWidth: NSViewRepresentable {
    let width: CGFloat

    func makeNSView(context: Context) -> Locker {
        let view = Locker()
        view.width = width
        return view
    }

    func updateNSView(_ view: Locker, context: Context) {
        view.width = width
        view.lock()
    }

    final class Locker: NSView {
        var width: CGFloat = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            lock()
            // SwiftUI sets the split view up as the window comes on screen; once more after it has.
            DispatchQueue.main.async { [weak self] in self?.lock() }
        }

        func lock() {
            var ancestor = superview
            while let current = ancestor, !(current is NSSplitView) { ancestor = current.superview }
            guard let split = ancestor as? NSSplitView, let controller = split.delegate as? NSSplitViewController,
                let sidebar = controller.splitViewItems.first, width > 0
            else { return }
            guard sidebar.minimumThickness != width || sidebar.maximumThickness != width else { return }
            sidebar.canCollapse = false
            sidebar.minimumThickness = width
            sidebar.maximumThickness = width
            split.setPosition(width, ofDividerAt: 0)
        }
    }
}

/// Sets the title of the window it's in.
private struct WindowTitle: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let title = title
        DispatchQueue.main.async { view.window?.title = title }
    }
}
