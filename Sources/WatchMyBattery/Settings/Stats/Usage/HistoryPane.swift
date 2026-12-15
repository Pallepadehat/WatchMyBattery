import SwiftUI

/// Settings › Stats › Usage: everything the history has kept, for as long as it's kept. How much battery each day (or
/// week) used, every app that used it, and, for each app, its days, its hours and how it compares with before.
/// Keeping, exporting and clearing the history is in Settings › General.
///
/// Laid out like Screen Time: a few numbers, a chart under them, and the apps. Each report is worked out once, when
/// the period or the history changes, never while drawing.
struct HistoryPane: View {
    /// How the apps are ranked.
    enum AppRanking: Hashable {
        /// How much of the battery each used over the period: what adds up.
        case batteryUsed
        /// What each draws in the hours it runs: what's heavier, whether it's open all day or for an hour.
        case whileRunning
    }

    /// What the apps open ranked by: how much they used, except in the preview renderer's pictures.
    @MainActor static var previewRanking = AppRanking.batteryUsed

    let model: AppModel
    /// The app whose page is open, by key. A page of its own within the pane, with a way back, the way System
    /// Settings opens a row.
    @State private var openApp: String?

    var body: some View {
        ZStack {
            if let key = openApp {
                AppHistoryPage(model: model, key: key) { show(nil) }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                HistoryOverview(model: model) { show($0) }
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .onAppear(perform: takeRequestedApp)
        .onChange(of: model.historyApp) { takeRequestedApp() }
    }

    private func show(_ key: String?) {
        withAnimation(.smooth(duration: 0.35)) { openApp = key }
    }

    /// The panel asked for an app's history: open it, once.
    private func takeRequestedApp() {
        guard let key = model.historyApp else { return }
        model.historyApp = nil
        openApp = key
    }
}
