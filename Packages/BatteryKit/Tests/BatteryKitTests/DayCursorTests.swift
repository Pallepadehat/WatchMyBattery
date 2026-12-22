import Foundation
import Testing

@testable import BatteryKit

struct DayCursorTests {
    /// Every hour of a year, over both changes of the clock, falls on the day the calendar says.
    @Test func agreesWithTheCalendar() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Copenhagen"))
        let start = Date(timeIntervalSinceReferenceDate: 750_000_000)
        var cursor = DayCursor(calendar: calendar)
        var days = 0
        for hour in 0..<(366 * 24) {
            let date = start.addingTimeInterval(Double(hour) * 3600)
            let previous = cursor.start
            let isAnother = cursor.move(to: date)
            #expect(cursor.start == calendar.startOfDay(for: date))
            #expect(isAnother == (cursor.start != previous))
            if isAnother { days += 1 }
        }
        #expect(days == 367)
    }

    @Test func skipsDaysWithNothingInThem() {
        var cursor = DayCursor(calendar: .current)
        let now = Date()
        let moves = [now, now, now.addingTimeInterval(5 * 24 * 3600)].map { cursor.move(to: $0) }
        #expect(moves == [true, false, true])
        #expect(cursor.start == Calendar.current.startOfDay(for: now.addingTimeInterval(5 * 24 * 3600)))
    }

    /// An app's change against the time before, from its hours alone, is what a whole report of that time gives.
    @Test func changeMatchesAFullReport() throws {
        let now = Date(timeIntervalSinceReferenceDate: 780_000_000)
        let app = BatteryHistory.AppIdentity(name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode")
        let hours: [UsageProfile.Hour] = (0..<960).map { index in
            let start: Date = UsageProfile.hourStart(of: now.addingTimeInterval(Double(index - 960) * 3600))
            let joules: [String: Double] = index % 3 == 0 ? [:] : [app.key: Double(2000 + index * 3)]
            return UsageProfile.Hour(
                start: start, batterySeconds: 3600, drained: 3, sampledSeconds: Double(3000 + index % 7 * 50), systemJoules: 30_000,
                measuredSeconds: 3000, appJoules: joules)
        }
        let known = UsageProfile.App(identity: app, firstSeen: hours[0].start, lastSeen: now)
        let profile = UsageProfile(hours: hours, apps: [app.key: known], lastLevel: nil, now: now, retention: 60 * 24 * 3600)
        for granularity in [UsageReport.Granularity.hour, .day, .week] {
            let start = now.addingTimeInterval(-10 * 24 * 3600)
            let report = try #require(profile.appReport(for: app.key, from: start, to: now, granularity: granularity))
            let whole = profile.report(from: start, to: now, granularity: granularity)
            let before = profile.report(
                from: whole.start.addingTimeInterval(-whole.end.timeIntervalSince(whole.start)), to: whole.start, granularity: granularity)
            let earlier = try #require(before.app(app.key)).joules / before.sampledSeconds
            let expected = try #require(report.averageWatts) / earlier - 1
            #expect(abs(try #require(report.change) - expected) < 1e-9)
        }
    }
}
