import Testing

@testable import BatteryKit

@Suite struct ReleaseVersionTests {
    @Test func parsesFullAndShortVersions() {
        #expect(ReleaseVersion("0.6.2") == ReleaseVersion(0, 6, 2))
        #expect(ReleaseVersion("0.7") == ReleaseVersion(0, 7, 0))
        #expect(ReleaseVersion("2") == ReleaseVersion(2, 0, 0))
        #expect(ReleaseVersion("1.2.3-beta") == ReleaseVersion(1, 2, 3))
    }

    @Test func rejectsTextThatIsNotAVersion() {
        #expect(ReleaseVersion("") == nil)
        #expect(ReleaseVersion("beta") == nil)
        #expect(ReleaseVersion(".1") == nil)
    }

    @Test func comparesPartByPartNotAsText() {
        #expect(ReleaseVersion(0, 9, 1) < ReleaseVersion(0, 10, 0))
        #expect(ReleaseVersion(0, 6, 2) < ReleaseVersion(0, 6, 10))
        #expect(ReleaseVersion(1, 0, 0) > ReleaseVersion(0, 99, 99))
    }

    @Test func describesItselfInFull() {
        #expect(ReleaseVersion("0.7")?.description == "0.7.0")
    }
}

@Suite struct WhatsNewScheduleTests {
    private let notes = [ReleaseVersion(0, 7, 0), ReleaseVersion(0, 8, 0), ReleaseVersion(0, 9, 0)]

    @Test func showsTheNotesOfTheVersionUpdatedTo() {
        #expect(WhatsNewSchedule.due(notes, lastSeen: ReleaseVersion(0, 6, 2), current: ReleaseVersion(0, 7, 0)) == [ReleaseVersion(0, 7, 0)])
    }

    @Test func gathersEveryVersionSkippedNewestFirst() {
        let due = WhatsNewSchedule.due(notes, lastSeen: ReleaseVersion(0, 6, 2), current: ReleaseVersion(0, 9, 1))
        #expect(due == [ReleaseVersion(0, 9, 0), ReleaseVersion(0, 8, 0), ReleaseVersion(0, 7, 0)])
    }

    @Test func showsNothingTwice() {
        #expect(WhatsNewSchedule.due(notes, lastSeen: ReleaseVersion(0, 7, 0), current: ReleaseVersion(0, 7, 0)).isEmpty)
    }

    @Test func showsNothingForAPatchWithoutNotes() {
        #expect(WhatsNewSchedule.due(notes, lastSeen: ReleaseVersion(0, 7, 0), current: ReleaseVersion(0, 7, 1)).isEmpty)
    }

    @Test func showsNothingFromTheFuture() {
        #expect(WhatsNewSchedule.due(notes, lastSeen: ReleaseVersion(0, 6, 2), current: ReleaseVersion(0, 6, 3)).isEmpty)
    }

    @Test func showsNothingAfterADowngrade() {
        #expect(WhatsNewSchedule.due(notes, lastSeen: ReleaseVersion(0, 9, 0), current: ReleaseVersion(0, 8, 0)).isEmpty)
    }
}
