import Foundation

/// Whole percentages as they're written where you are: "80%", or "80 %" in Danish.
public enum PercentFormat {
    /// A battery level or another whole number of percent: 80 → "80%".
    public static func level(_ percent: Int) -> String {
        share(Double(percent) / 100)
    }

    /// A share of something, 0–1, rounded to a whole percent: 0.8 → "80%".
    public static func share(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }
}
