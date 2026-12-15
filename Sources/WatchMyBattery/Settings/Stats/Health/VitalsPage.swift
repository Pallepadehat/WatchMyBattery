import BatteryKit
import SwiftUI

/// The pages behind Stats › Health's rows.
enum VitalsPage: String, CaseIterable, Identifiable {
    case temperature, level, power, voltage, health
    case capacity, cells, resistance, stress, depth

    var id: Self { self }

    /// The vital signs over the period, with the readings to show and the period before to compare with.
    static let history: [VitalsPage] = [.temperature, .level, .power, .voltage, .health]
    /// How the battery is ageing: from the longevity log, and the vitals and health over months.
    static let longevity: [VitalsPage] = [.capacity, .cells, .resistance, .stress, .depth]

    var isLongevity: Bool { Self.longevity.contains(self) }

    var title: LocalizedStringKey {
        switch self {
        case .temperature: "Temperature"
        case .level: "Charge Level"
        case .power: "Power"
        case .voltage: "Voltage"
        case .health: "Health"
        case .capacity: "Capacity"
        case .cells: "Cell Balance"
        case .resistance: "Internal Resistance"
        case .stress: "Stress"
        case .depth: "Discharge Depth"
        }
    }

    var symbol: String {
        switch self {
        case .temperature: "thermometer.medium"
        case .level: "battery.75percent"
        case .power: "bolt.fill"
        case .voltage: "waveform.path.ecg"
        case .health: "heart.fill"
        case .capacity: "battery.100percent"
        case .cells: "square.split.1x2.fill"
        case .resistance: "bolt.horizontal.fill"
        case .stress: "flame.fill"
        case .depth: "chart.bar.fill"
        }
    }

    var color: Color {
        switch self {
        case .temperature: .orange
        case .level: .green
        case .power: .blue
        case .voltage: .teal
        case .health: .pink
        case .capacity: .green
        case .cells: .indigo
        case .resistance: .purple
        case .stress: .red
        case .depth: .cyan
        }
    }

    /// What the page is about, and what's good to know.
    var about: LocalizedStringKey {
        switch self {
        case .temperature:
            "The battery's own temperature, from its sensors. Around 35 °C while charging is normal. From 38 °C, charging slows down and time spent this warm wears a battery faster; from 40 °C, macOS holds back charging. Keeping the Mac out of the sun and off soft surfaces while it charges helps."
        case .level:
            "How low and high the charge went in each hour, day or week. Batteries last longest kept between about 20 and 80 percent; a charge limit (Settings › Charging) keeps the top end down for you."
        case .power:
            "What the whole Mac drew, and what came in from the charger. The difference, plugged in, is what charged the battery; when the Mac draws more than the charger gives, the battery makes up the rest."
        case .voltage:
            "A full battery reads higher, an empty one lower. It drops a little under load and rises while charging. Over months, the voltage at the same charge level drifts a little lower as a battery wears."
        case .health:
            "The battery's maximum capacity against when it was new, and its charge cycles: a cycle is a full battery used, in one go or over several days. Read once a day from macOS's own figures, and kept for good, so you can see the battery wear over the years."
        case .capacity:
            "What the battery was made to hold and what it holds now, in milliamp-hours and watt-hours, from the battery's own controller: macOS rounds the same figures into its maximum capacity. Where it's headed is worked out from how the capacity moved over the last months; a battery is usually considered worn at 80 percent, where Apple replaces one under warranty."
        case .cells:
            "A MacBook's battery is a few cells in a row, and they share every charge and discharge, so at rest they should read within a few hundredths of a volt of each other. One drifting away from the others is an early sign of a weak cell. Only readings at rest count: under load, every battery's cells spread a little."
        case .resistance:
            "How much the battery holds back as current flows, worked out from how its voltage dips when the Mac suddenly draws more. It rises slowly as a battery wears, and a battery with high resistance can't deliver bursts of power, and runs warmer. It reads higher in the cold, so compare months rather than days. The battery's own controller keeps a figure too, shown as its change."
        case .stress:
            "The two things that wear a battery most are sitting full and being warm. The score adds up the time it spent full or at 38 °C and above in a typical day: under 3 hours is low, over 8 hours high. Time held at a charge limit below full counts as saved."
        case .depth:
            "How far each discharge went, from unplugging to plugging in again. Shallow discharges are kinder to a battery than deep ones, and a charge cycle is a whole battery used in pieces: 40 percent one day and 60 the next is one cycle."
        }
    }
}

extension VitalsPage {
    /// A row's line: what the period says about it, in a few words.
    func summary(in reports: VitalsReports) -> String? {
        if isLongevity { return reports.longevity.flatMap { LongevitySummary.line(self, in: $0) } }
        return summary(in: reports.current)
    }

    /// A row's sparkline.
    func sparkline(in reports: VitalsReports) -> [Double] {
        if isLongevity { return reports.longevity.map { LongevitySummary.sparkline(self, in: $0) } ?? [] }
        return sparkline(in: reports.current)
    }

    /// The line for one of the vital signs over the period.
    private func summary(in report: VitalsReport) -> String? {
        let whole = report.whole.stats
        switch self {
        case .temperature:
            guard let mean = whole.temperature.mean, let high = whole.temperature.high else { return nil }
            if VitalsText.readsTheSame(mean, high, { VitalsText.temperature($0) }) {
                return String(localized: "Around \(VitalsText.temperature(mean))")
            }
            return String(localized: "Average \(VitalsText.temperature(mean)), up to \(VitalsText.temperature(high))")
        case .level:
            guard let low = whole.level.low, let high = whole.level.high, let share = report.pluggedInShare else { return nil }
            let charger = VitalsText.percent(share)
            if VitalsText.readsTheSame(low, high, { VitalsText.percent($0 / 100) }) {
                return String(localized: "Stayed at \(VitalsText.percent(low / 100)), on the charger \(charger) of the time")
            }
            return String(localized: "Down to \(VitalsText.percent(low / 100)), on the charger \(charger) of the time")
        case .power:
            guard let mean = whole.system.mean, let high = whole.system.high else { return nil }
            if VitalsText.readsTheSame(mean, high, { VitalsText.watts($0) }) {
                return String(localized: "The Mac drew about \(VitalsText.watts(mean))")
            }
            return String(localized: "The Mac drew \(VitalsText.watts(mean)) on average, up to \(VitalsText.watts(high))")
        case .voltage:
            guard let low = whole.voltage.low, let high = whole.voltage.high else { return nil }
            guard let spread = VitalsText.spread(low, high, digits: 2) else { return String(localized: "Steady at \(VitalsText.volts(low))") }
            return String(localized: "Between \(spread) V")
        case .health:
            let latest = report.health.last ?? report.healthBefore
            guard let capacity = latest?.maximumCapacity else { return nil }
            if let cycles = latest?.cycleCount {
                return String(localized: "\(VitalsText.percent(capacity)) maximum capacity, \(cycles) cycles")
            }
            return String(localized: "\(VitalsText.percent(capacity)) maximum capacity")
        case .capacity, .cells, .resistance, .stress, .depth:
            return nil
        }
    }

    /// The average in each hour, day or week.
    private func sparkline(in report: VitalsReport) -> [Double] {
        switch self {
        case .temperature: report.periods.compactMap(\.stats.temperature.mean)
        case .level: report.periods.compactMap(\.stats.level.mean)
        case .power: report.periods.compactMap(\.stats.system.mean)
        case .voltage: report.periods.compactMap(\.stats.voltage.mean)
        case .health: report.health.compactMap(\.maximumCapacity)
        case .capacity, .cells, .resistance, .stress, .depth: []
        }
    }
}

/// 24 hours, by the hour, then Stats › Usage's periods.
struct VitalsPeriod {
    let days: Int

    /// "24H", "7D", "3M", "1Y": short, like the Health app's.
    var title: LocalizedStringResource {
        switch days {
        case 1: "24H"
        case 90: "3M"
        case 365: "1Y"
        default: "\(days)D"
        }
    }

    var granularity: UsageReport.Granularity {
        days == 1 ? .hour : HistoryPeriod(rawValue: days)?.granularity ?? .day
    }

    func start(endingAt now: Date) -> Date {
        if days == 1 {
            let hour = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
            return hour.addingTimeInterval(-23 * 3600)
        }
        return HistoryPeriod(rawValue: days)?.start(endingAt: now) ?? now.addingTimeInterval(-Double(days) * 24 * 3600)
    }

    /// Where the same length of time before `start` begins.
    func start(before start: Date) -> Date {
        if days == 1 { return start.addingTimeInterval(-24 * 3600) }
        return Calendar.current.date(byAdding: .day, value: -days, to: start) ?? start.addingTimeInterval(-Double(days) * 24 * 3600)
    }

    static func available(keeping retention: HistoryRetention) -> [VitalsPeriod] {
        [VitalsPeriod(days: 1)] + HistoryPeriod.available(keeping: retention).map { VitalsPeriod(days: $0.rawValue) }
    }
}

/// "24H | 7D | 14D | …": the periods the history keeps, for Stats › Health and Stats › Charging.
struct VitalsPeriodPicker: View {
    /// The period chosen, kept even while the history doesn't reach that far.
    @Binding var days: Int
    /// The one shown: the chosen one, or what stands in for it.
    let shownDays: Int
    let retention: HistoryRetention

    var body: some View {
        Picker("Period", selection: Binding(get: { shownDays }, set: { value in withAnimation(.snappy(duration: 0.25)) { days = value } })) {
            ForEach(VitalsPeriod.available(keeping: retention), id: \.days) { period in
                Text(period.title).tag(period.days)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }
}
