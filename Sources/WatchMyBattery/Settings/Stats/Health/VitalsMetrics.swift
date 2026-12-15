import BatteryKit
import SwiftUI

/// The numbers over each of Stats › Health's charts, for the period, each with how it changed when comparing.
enum VitalsMetrics {
    static func temperature(_ report: VitalsReport, previous: VitalsReport?) -> [MetricItem] {
        let stats = report.whole.stats.temperature
        var metrics: [MetricItem] = []
        if let mean = stats.mean {
            metrics.append(
                MetricItem(
                    title: Text("Average"), value: VitalsText.temperature(mean, digits: 1),
                    change: ChangeText.number(
                        VitalsText.displayTemperature(mean), previous?.whole.stats.temperature.mean.map(VitalsText.displayTemperature), suffix: "°",
                        digits: 1, higherIsWorse: true)))
        }
        if let low = stats.low, let high = stats.high,
            let range = VitalsText.spread(VitalsText.displayTemperature(low), VitalsText.displayTemperature(high))
        {
            metrics.append(MetricItem(title: Text("Range"), value: range, unit: Text(VitalsText.temperatureUnitSymbol)))
        }
        if report.whole.coveredSeconds > 0 {
            let warm = report.whole.warmSeconds
            metrics.append(
                MetricItem(
                    title: Text("Time Warm"), value: warm >= 60 ? HistoryText.duration(warm) : String(localized: "None"),
                    color: warm >= 3600 ? .orange : .primary,
                    help: Text("About how long the battery was at 38 °C or above, where charging slows down and wear adds up."),
                    change: previous.flatMap { before in
                        warm >= 60 || before.whole.warmSeconds >= 60 ? ChangeText.duration(warm, before.whole.warmSeconds) : nil
                    }))
        }
        return metrics
    }

    static func level(_ report: VitalsReport, previous: VitalsReport?) -> [MetricItem] {
        let stats = report.whole.stats.level
        let before = previous?.whole.stats.level
        var metrics: [MetricItem] = []
        if let low = stats.low {
            metrics.append(
                MetricItem(
                    title: Text("Lowest"), value: VitalsText.percent(low / 100),
                    change: ChangeText.number(low, before?.low, suffix: "%", digits: 0, higherIsWorse: false)))
        }
        // Only when it reads apart from the lowest.
        if let high = stats.high, stats.low.map({ VitalsText.readsTheSame($0, high) { VitalsText.percent($0 / 100) } }) != true {
            metrics.append(MetricItem(title: Text("Highest"), value: VitalsText.percent(high / 100)))
        }
        if let mean = stats.mean {
            metrics.append(
                MetricItem(
                    title: Text("Average"), value: VitalsText.percent(mean / 100),
                    change: ChangeText.number(mean, before?.mean, suffix: "%", digits: 0, higherIsWorse: nil)))
        }
        if let share = report.pluggedInShare {
            metrics.append(
                MetricItem(
                    title: Text("On the Charger"), value: VitalsText.percent(share), unit: Text("of the time"),
                    change: ChangeText.number(share * 100, previous?.pluggedInShare.map { $0 * 100 }, suffix: "%", digits: 0, higherIsWorse: nil)))
        }
        return metrics
    }

    static func power(_ report: VitalsReport, previous: VitalsReport?) -> [MetricItem] {
        let whole = report.whole.stats
        let before = previous?.whole.stats.system
        var metrics: [MetricItem] = []
        if let mean = whole.system.mean {
            metrics.append(
                MetricItem(
                    title: Text("Mac Average"), value: VitalsText.watts(mean),
                    change: ChangeText.number(mean, before?.mean, suffix: " W", digits: 1, higherIsWorse: true)))
        }
        // Only when it reads apart from the average.
        if let high = whole.system.high, whole.system.mean.map({ VitalsText.readsTheSame($0, high) { VitalsText.watts($0) } }) != true {
            metrics.append(
                MetricItem(
                    title: Text("Mac Peak"), value: VitalsText.watts(high),
                    change: ChangeText.number(high, before?.high, suffix: " W", digits: 0, higherIsWorse: true)))
        }
        if let mean = whole.charging.mean {
            metrics.append(MetricItem(title: Text("Charging Average"), value: VitalsText.watts(mean)))
        }
        if let high = whole.charger.high {
            metrics.append(MetricItem(title: Text("Charger Peak"), value: VitalsText.watts(high)))
        }
        return metrics
    }

    static func voltage(_ report: VitalsReport, previous: VitalsReport?) -> [MetricItem] {
        let stats = report.whole.stats.voltage
        var metrics: [MetricItem] = []
        if let mean = stats.mean {
            metrics.append(
                MetricItem(
                    title: Text("Average"), value: VitalsText.volts(mean),
                    change: ChangeText.number(mean, previous?.whole.stats.voltage.mean, suffix: " V", digits: 2, higherIsWorse: nil)))
        }
        if let low = stats.low, let high = stats.high, let range = VitalsText.spread(low, high, digits: 2) {
            metrics.append(MetricItem(title: Text("Range"), value: range, unit: Text(verbatim: "V")))
        }
        return metrics
    }

    static func health(_ report: VitalsReport) -> [MetricItem] {
        let latest = report.health.last ?? report.healthBefore
        var metrics = [
            latest?.maximumCapacity.map { MetricItem(title: Text("Maximum Capacity"), value: VitalsText.percent($0)) },
            latest?.cycleCount.map { MetricItem(title: Text("Cycles"), value: $0.formatted()) },
        ].compactMap { $0 }
        if let change = report.capacityChange {
            let points = (abs(change) * 100).formatted(.number.precision(.fractionLength(0...1)))
            metrics.append(
                MetricItem(
                    title: Text("Capacity Change"), value: change == 0 ? String(localized: "None") : (change < 0 ? "−" : "+") + points,
                    unit: change == 0 ? nil : Text("points"), color: change < 0 ? .orange : .primary))
        }
        if let added = report.cyclesAdded {
            metrics.append(MetricItem(title: Text("Cycles Added"), value: "+" + added.formatted()))
        }
        return metrics
    }
}
