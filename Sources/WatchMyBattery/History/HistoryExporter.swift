import AppKit
import BatteryKit
import UniformTypeIdentifiers

/// Saves the history where you choose, and shows it in Finder.
enum HistoryExporter {
    /// Does nothing when the panel is cancelled; throws when the file couldn't be written.
    static func export(_ format: HistoryExport.Format, from model: AppModel) throws {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = HistoryExport.suggestedFileName(format)
        panel.allowedContentTypes = [format == .json ? .json : .commaSeparatedText]
        panel.canCreateDirectories = true
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try model.history.export(format, sleeps: model.sleep.log).write(to: url, options: .atomic)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
