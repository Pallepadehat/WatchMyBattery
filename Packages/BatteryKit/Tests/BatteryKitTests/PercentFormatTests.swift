import Foundation
import Testing

@testable import BatteryKit

struct PercentFormatTests {
    @Test func levelsAndSharesReadTheSame() {
        #expect(PercentFormat.level(80) == PercentFormat.share(0.8))
        #expect(PercentFormat.level(80) == (0.8).formatted(.percent.precision(.fractionLength(0))))
    }

    @Test func roundsToAWholePercent() {
        #expect(PercentFormat.share(0.296) == PercentFormat.level(30))
        #expect(PercentFormat.share(1.5) == PercentFormat.level(150))
    }
}
