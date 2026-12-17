import Foundation
import Testing

@testable import BatteryKit

/// 0.8.0's "what woke my Mac": the power log's lines, and a night of them made readable.
struct WakeTimelineTests {
    private let start = Date(timeIntervalSince1970: 1_797_400_000)

    private func wake(_ minutes: Double, _ reason: WakeReason = .network, level: Int = 80, pluggedIn: Bool = false, kind: PowerLogEvent.Kind = .darkWake)
        -> PowerLogEvent
    {
        PowerLogEvent(date: start.addingTimeInterval(minutes * 60), kind: kind, reason: reason, level: level, isPluggedIn: pluggedIn)
    }

    private func sleep(_ minutes: Double) -> PowerLogEvent { wake(minutes, .other, kind: .sleep) }

    private func timeline(_ events: [PowerLogEvent], hours: Double = 8, endLevel: Int = 80) -> WakeTimeline {
        WakeTimeline(events: events, from: start, to: start.addingTimeInterval(hours * 3600), endLevel: endLevel)
    }

    /// Messages as macOS 27 writes them, and a few from Intel Macs.
    @Test(arguments: [
        ("DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty/", WakeReason.network),
        ("DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty bluetooth-pcie/", .bluetooth),
        ("DarkWake from Deep Idle [CDNP] : due to NUB.SPMI0.SW3.IRQ nub-spmi0.0x02 rtc/Maintenance", .scheduled),
        ("DarkWake from Deep Idle [CDNP] : due to NUB.SPMI0.SW3.IRQ nub-spmi0.0x02 rtc/SleepService", .scheduled),
        ("DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake(0x70070000) USB-C_plug SMC.OutboxNotEmpty nub-spmi-a0.0x59/", .charger),
        ("Wake from Deep Idle [CDNVA] : due to smc.sysState.Wake(0x70070000) lid SMC.OutboxNotEmpty RTP.multi-touch/HID Activity", .lid),
        ("Wake from Deep Idle [CDNVA] : due to MTP.DOCK.CHANNELS.AP0.IRQ RTP.multi-touch/HID Activity", .person),
        ("Wake from Deep Idle [CDNVA] : due to smc.sysState.Wake(0x70070000) pwrbtn SMC.OutboxNotEmpty/UserActivity Assertion", .person),
        ("DarkWake from Deep Idle [CDNP] : due to wifibt bluetooth-pcie/UserActivity Assertion", .person),
        ("DarkWake to FullWake from Deep Idle [CDNVAP] : due to Notification", .other),
        ("Wake from Standby [CDNVA] : due to EC.LidOpen/Lid Open", .lid),
        ("DarkWake from Normal Sleep [CDNPB] : due to ARPT/Network", .network),
        ("", .other),
    ]) func readsTheReason(message: String, reason: WakeReason) {
        #expect(WakeReason(logMessage: message) == reason)
    }

    @Test func parsesTheLog() throws {
        let events = PowerLogReader.parse(
            """
            1797496219|Sleep|74|Batt|Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active
            1797496224|DarkWake|74|BATT|DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty/
            1797496243|Wake|73|AC|DarkWake to FullWake from Deep Idle [CDNVA] : due to HID Activity
            1797496250|Sleep|73|AC|Entering DarkWake state due to 'Notification Wake Back to Sleep':TCPKeepAlive=active
            nonsense
            1797496260|Assertions|73|AC|Something else
            """)
        #expect(events.map(\.kind) == [.sleep, .darkWake, .darkToFull])
        #expect(events.map(\.level) == [74, 74, 73])
        #expect(events.map(\.isPluggedIn) == [false, false, true])
        #expect(events[1].reason == .network)
        #expect(events[1].date == Date(timeIntervalSince1970: 1_797_496_224))
    }

    @Test func wakesCloseTogetherAreOneRun() throws {
        let timeline = timeline([
            wake(10), sleep(11), wake(15), sleep(16), wake(16.5, .bluetooth), sleep(17), wake(20), sleep(22),
            // An hour on: another run.
            wake(90), sleep(91),
        ])
        #expect(timeline.runs.map(\.reason) == [.network, .bluetooth, .network])
        #expect(timeline.runs.map(\.count) == [3, 1, 1])
        #expect(timeline.runs[0].awake == 4 * 60)
        #expect(timeline.count == 5)
        #expect(timeline.endedBy == nil)
    }

    @Test func theWakeThatEndsItIsntOneOfThem() {
        let timeline = timeline([wake(10), sleep(11), wake(479.9, .lid, kind: .fullWake)])
        #expect(timeline.count == 1)
        #expect(timeline.endedBy == .lid)
        // Woken in the dark by the network, then by someone: they ended it.
        let dark = self.timeline([wake(479.5), wake(479.9, .person, kind: .darkToFull)])
        #expect(dark.count == 0)
        #expect(dark.endedBy == .person)
        // "Notification" doesn't hide the charger behind it.
        #expect(self.timeline([wake(479.5, .charger), wake(479.6, .other, kind: .darkToFull)]).endedBy == .charger)
    }

    @Test func drainGoesToTheWakeBeforeIt() {
        let timeline = timeline(
            [wake(10, level: 80), sleep(11), wake(60, .bluetooth, level: 78), sleep(61), wake(120, level: 78), sleep(121)], endLevel: 75)
        #expect(timeline.runs.map(\.used) == [2, 0, 3])
    }

    @Test func drainIsUnknownOnTheAdapter() {
        let timeline = timeline([wake(10, level: 80), sleep(11), wake(60, level: 70, pluggedIn: true), sleep(61)], endLevel: 60)
        #expect(timeline.runs.map(\.used) == [0, 0])
    }

    @Test func wakesOutsideTheSleepDontCount() {
        #expect(timeline([wake(-5), sleep(-4), wake(10), sleep(11), wake(600)]).count == 1)
        #expect(timeline([]) == WakeTimeline())
    }

    @Test func aRestlessNightStaysSmall() {
        // Every twenty minutes for three days, each further apart than a run reaches, taking turns.
        let events = (0..<216).flatMap { index -> [PowerLogEvent] in
            let minutes = Double(index) * 20
            return [wake(minutes, index.isMultiple(of: 2) ? .network : .scheduled), sleep(minutes + 1)]
        }
        let timeline = timeline(events, hours: 72)
        #expect(timeline.runs.count <= WakeTimeline.maximumRuns)
        #expect(timeline.count == 216)
        #expect(abs(timeline.awake - 216 * 60) < 0.001)
    }

    @Test func addsUpSeveralSleeps() {
        let one = timeline([wake(10), sleep(11), wake(60, .bluetooth), sleep(61)])
        let totals = WakeTimeline.totals(of: [one, timeline([wake(10), sleep(12)])])
        #expect(totals.map(\.reason) == [.network, .bluetooth])
        #expect(totals.map(\.count) == [2, 1])
        #expect(totals[0].awake == 180)
    }

    @Test func aFileForEachDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Copenhagen"))
        let evening = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 28, hour: 23)))
        let files = PowerLogReader.files(from: evening, to: evening.addingTimeInterval(8 * 3600), calendar: calendar)
        #expect(files.map(\.lastPathComponent) == ["2026.02.28.asl", "2026.03.01.asl"])
    }

    /// A log from before 0.8.0 has no wakes, and still opens.
    @Test func olderSleepLogsStillOpen() throws {
        let old = #"{"sessions":[{"start":1000,"end":30000,"startLevel":80,"endLevel":70,"wasPluggedIn":false}]}"#
        var log = try JSONDecoder().decode(SleepLog.self, from: Data(old.utf8))
        #expect(log.sessions.count == 1)
        #expect(log.sessions[0].wakes == nil)
        log.setWakes(WakeTimeline(endedBy: .lid), forSleepAt: log.sessions[0].start)
        #expect(try JSONDecoder().decode(SleepLog.self, from: JSONEncoder().encode(log)) == log)
    }
}
