import Foundation
import Testing

@testable import BatteryKit

/// 0.6.1's lighter footprint: an iPhone on Wi‑Fi coming and going on its own isn't read every time.
@Suite struct LighterTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func aNewPhoneIsReadAsItArrives() {
        let throttle = DeviceReadThrottle()
        #expect(throttle.shouldRead(after: .arrived, connected: ["phone"], now: now))
    }

    @Test func aPhoneComingBackSoonIsNotReadAgain() {
        var throttle = DeviceReadThrottle()
        throttle.noteRead(of: ["phone"], at: now)
        // Asleep and awake again on Wi‑Fi a minute later: its reading is fresh enough.
        #expect(!throttle.shouldRead(after: .arrived, connected: ["phone"], now: now + 60))
        // A while later it's worth a read again.
        #expect(throttle.shouldRead(after: .arrived, connected: ["phone"], now: now + DeviceReadThrottle.interval))
    }

    @Test func anotherDeviceArrivingIsStillRead() {
        var throttle = DeviceReadThrottle()
        throttle.noteRead(of: ["phone"], at: now)
        #expect(throttle.shouldRead(after: .arrived, connected: ["phone", "pad"], now: now + 30))
    }

    @Test func aDeviceLeavingIsNeverRead() {
        let throttle = DeviceReadThrottle()
        #expect(!throttle.shouldRead(after: .left, connected: [], now: now))
        #expect(!throttle.shouldRead(after: .left, connected: ["pad"], now: now))
    }

    @Test func trustJustTappedIsAlwaysRead() {
        var throttle = DeviceReadThrottle()
        throttle.noteRead(of: ["phone"], at: now)
        #expect(throttle.shouldRead(after: .changed, connected: ["phone"], now: now + 5))
    }
}
