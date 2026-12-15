import BatteryKit
import Foundation

/// How far back the panel's history looks.
enum HistoryRange: String, CaseIterable, Identifiable {
    case day
    case tenDays

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .day: "24 Hours"
        case .tenDays: "10 Days"
        }
    }
}

/// How long the hourly history is kept.
enum HistoryRetention: Int, CaseIterable, Identifiable {
    case twoWeeks = 14
    case month = 30
    case threeMonths = 90
    case year = 365

    var id: Self { self }
    var interval: TimeInterval { TimeInterval(rawValue) * 24 * 3600 }

    var title: LocalizedStringResource {
        switch self {
        case .twoWeeks: "2 Weeks"
        case .month: "1 Month"
        case .threeMonths: "3 Months"
        case .year: "1 Year"
        }
    }
}

/// How far back Settings › Stats › Usage looks. Never further than the history is kept (see ``HistoryRetention``).
enum HistoryPeriod: Int, CaseIterable, Identifiable {
    case week = 7
    case twoWeeks = 14
    case month = 30
    case threeMonths = 90
    case year = 365

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .week: "7 Days"
        case .twoWeeks: "14 Days"
        case .month: "30 Days"
        case .threeMonths: "3 Months"
        case .year: "1 Year"
        }
    }

    /// "than the month before": what an app's trend is compared with.
    var before: LocalizedStringResource {
        switch self {
        case .week: "than the week before"
        case .twoWeeks: "than the 2 weeks before"
        case .month: "than the month before"
        case .threeMonths: "than the 3 months before"
        case .year: "than the year before"
        }
    }

    /// A bar a day, or a bar a week over a year, so the bars stay wide enough to read.
    var granularity: UsageReport.Granularity { self == .year ? .week : .day }

    /// The first day in it, ending with today.
    func start(endingAt now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(rawValue - 1), to: today) ?? today
    }

    /// The periods there's history for, kept as long as `retention`.
    static func available(keeping retention: HistoryRetention) -> [HistoryPeriod] {
        allCases.filter { $0.rawValue <= retention.rawValue }
    }

    /// This one, or the longest there's history for.
    func limited(to retention: HistoryRetention) -> HistoryPeriod {
        rawValue <= retention.rawValue ? self : Self.available(keeping: retention).last ?? .week
    }
}
