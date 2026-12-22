import Foundation

/// Tells which day each of a run of dates, in order, falls on. Asking the calendar costs a microsecond or so, which adds
/// up over months of hours: this asks once a day.
struct DayCursor {
    let calendar: Calendar
    /// The day the last date fell on, by its start.
    private(set) var start = Date.distantPast
    private var end = Date.distantPast

    init(calendar: Calendar) {
        self.calendar = calendar
    }

    /// Moves on to `date`, which isn't before the last one. `true` when that's another day.
    mutating func move(to date: Date) -> Bool {
        guard date >= end else { return false }
        start = calendar.startOfDay(for: date)
        end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(24 * 3600)
        return true
    }
}
