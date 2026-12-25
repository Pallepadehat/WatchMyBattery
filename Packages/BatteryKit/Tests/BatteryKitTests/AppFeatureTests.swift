import Testing

@testable import BatteryKit

@Suite struct AppFeatureTests {
    @Test func startsWithEverything() {
        #expect(FeatureSet.everything.on == AppFeature.allCases)
        #expect(FeatureSet.everything.kit == .everything)
        #expect(FeatureSet.everything.hiddenPanelItems.isEmpty)
    }

    @Test func survivesBeingSaved() {
        for kit in FeatureSet.Kit.allCases {
            let features = kit.features
            #expect(FeatureSet(savedOff: features.savedOff) == features)
            #expect(features.kit == kit)
        }
    }

    @Test func leavesOutUnknownNames() {
        #expect(FeatureSet(savedOff: ["fromTheFuture", "sleep"]).off == [.sleep])
    }

    @Test func insightsGoAndComeBackWithTheHistory() {
        var features = FeatureSet.everything
        features.set(.history, false)
        #expect(!features.isOn(.insights))
        #expect(features.hiddenPanelItems == [.history, .insights])
        features.set(.history, true)
        #expect(features == .everything)
    }

    @Test func turningOnInsightsTurnsOnTheHistory() {
        var features = FeatureSet.Kit.justTheBattery.features
        features.set(.insights, true)
        #expect(features.on == [.history, .insights])
    }

    /// Off by hand and off for want of the history look the same, so they count as the same kit.
    @Test func aKitIsWhatIsOnNotHowItGotThere() {
        var features = FeatureSet.Kit.justTheBattery.features
        features.set(.insights, true)
        features.set(.history, false)
        #expect(features.kit == .justTheBattery)
    }

    @Test func justTheBatteryKeepsTheBasicsInThePanel() {
        let left = Set(PanelItem.allCases).subtracting(FeatureSet.Kit.justTheBattery.features.hiddenPanelItems)
        #expect(left == [.battery, .timeLeft, .charger, .lowPowerMode])
    }

    @Test func aFeatureTurnedOnShowsInThePanelAgain() {
        var layout = PanelLayout.standard
        layout.apply(.minimal)
        layout.reveal([.sleep])
        #expect(layout.shows(.sleep))
        #expect(!layout.shows(.history))
    }

    /// One row hidden by hand stays hidden, as the feature shows without it.
    @Test func revealingLeavesAPartlyHiddenFeatureAlone() {
        var layout = PanelLayout.standard
        layout.setShows(.voltage, false)
        layout.reveal([.health])
        #expect(!layout.shows(.voltage))
    }
}
