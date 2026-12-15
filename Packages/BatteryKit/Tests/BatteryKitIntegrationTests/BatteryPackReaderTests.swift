import Foundation
import Testing

@testable import BatteryKit

/// Reads this Mac's own battery pack. Skips itself on a Mac without a battery.
@Suite(.tags(.system))
struct BatteryPackReaderTests {
    @Test(.enabled(if: Machine.hasBattery)) func readsThisMacsPack() throws {
        let pack = try #require(BatteryPackReader.read())
        let design = try #require(pack.designCapacity)
        #expect((1000...20000).contains(design))
        if let nominal = pack.nominalCapacity { #expect(nominal > design / 3 && nominal < design * 3 / 2) }
        if let ratio = pack.capacityRatio { #expect((0.3...1.5).contains(ratio)) }
        // A MacBook's cells, in series: two to four of them, within half a volt of each other.
        if !pack.cellVoltages.isEmpty {
            #expect((2...4).contains(pack.cellVoltages.count))
            #expect((pack.cellGap ?? 0) < 0.5)
        }
    }

    @Test(.enabled(if: Machine.hasBattery)) func readsQuickly() {
        let clock = ContinuousClock()
        let took = clock.measure { for _ in 0..<20 { _ = BatteryPackReader.read() } }
        // Read every five minutes; well under a millisecond each is what's expected.
        #expect(took / 20 < .milliseconds(5))
    }
}
