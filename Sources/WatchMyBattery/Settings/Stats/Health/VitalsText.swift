import Foundation

/// How the battery's vital signs read: in the region's temperature unit, with as many decimals as they need.
enum VitalsText {
    /// °C or °F, as this Mac's region has it.
    static let temperatureUnit = UnitTemperature(forLocale: .current, usage: .weather)

    static var temperatureUnitSymbol: String { temperatureUnit == .fahrenheit ? "°F" : "°C" }

    /// From °C to the region's unit.
    static func displayTemperature(_ celsius: Double) -> Double {
        Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: temperatureUnit).value
    }

    /// "33°"; `converted` is false for a value already in the region's unit.
    static func temperature(_ value: Double, digits: Int = 0, converted: Bool = true) -> String {
        number(converted ? displayTemperature(value) : value, digits: digits) + "°"
    }

    static func volts(_ volts: Double, digits: Int = 2) -> String { number(volts, digits: max(digits, 2)) + " V" }

    /// "7.3 W" under 10 W, "15 W" above, with more digits if asked.
    static func watts(_ watts: Double, digits: Int = 0) -> String {
        number(watts, digits: max(digits, watts < 10 && watts != 0 ? 1 : 0)) + " W"
    }

    static func percent(_ fraction: Double, digits: Int = 0) -> String { fraction.formatted(.percent.precision(.fractionLength(digits))) }

    static func number(_ value: Double, digits: Int) -> String { value.formatted(.number.precision(.fractionLength(digits))) }

    /// "28–36", with a decimal more when whole numbers would read as one value ("29.6–30.4"); `nil` when even then
    /// there's no spread to show.
    static func spread(_ low: Double, _ high: Double, digits: Int = 0) -> String? {
        for places in [digits, digits + 1] {
            let from = number(low, digits: places)
            let to = number(high, digits: places)
            if from != to { return "\(from)–\(to)" }
        }
        return nil
    }

    /// Two values that read the same once rounded: there's no point showing both.
    static func readsTheSame(_ a: Double, _ b: Double, _ text: (Double) -> String) -> Bool { text(a) == text(b) }
}
