import Foundation
import Testing

@testable import BatteryKit

/// The power log against this Mac's own. A Mac that never slept (a CI runner) may have none, which isn't a failure.
struct PowerLogReaderTests {
    @Test func readsThisMacsLog() {
        let now = Date()
        guard let events = PowerLogReader.events(from: now.addingTimeInterval(-24 * 3600), to: now) else { return }
        #expect(events.allSatisfy { $0.date >= now.addingTimeInterval(-24 * 3600 - 2) && $0.date <= now.addingTimeInterval(60) })
        // Reasons this macOS gives that aren't known would all end up as "other".
        let wakes = events.filter { $0.kind != .sleep }
        if wakes.count >= 20 { #expect(wakes.filter { $0.reason == .other }.count * 2 < wakes.count) }
    }

    @Test func aDayWithoutALogIsNil() {
        let longAgo = Date(timeIntervalSince1970: 1_000_000_000)
        #expect(PowerLogReader.events(from: longAgo, to: longAgo.addingTimeInterval(3600)) == nil)
    }
}
