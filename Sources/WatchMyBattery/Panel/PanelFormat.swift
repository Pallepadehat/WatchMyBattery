import Foundation

/// Formatting shared by the panel's rows and cards.
enum PanelFormat {
    /// "80%", for a whole-number level such as a charge target.
    static func percent(_ level: Int) -> String {
        (Double(level) / 100).formatted(.percent.precision(.fractionLength(0)))
    }
}
