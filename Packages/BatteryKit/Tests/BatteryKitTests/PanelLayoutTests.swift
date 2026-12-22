import Testing

@testable import BatteryKit

@Suite struct PanelLayoutTests {
    @Test func startsWithEverythingInOrder() {
        #expect(PanelLayout.standard.visible == PanelItem.allCases)
        #expect(PanelLayout.standard.preset == .everything)
    }

    @Test func survivesBeingSaved() {
        var layout = PanelLayout.standard
        layout.move(.history, to: 0, among: Set(PanelItem.allCases))
        layout.setShows(.sleep, false)
        #expect(PanelLayout(savedOrder: layout.savedOrder, savedHidden: layout.savedHidden) == layout)
    }

    @Test func leavesOutUnknownAndRepeatedNames() {
        let layout = PanelLayout(savedOrder: ["history", "fromTheFuture", "history", "battery"], savedHidden: ["fromTheFuture", "sleep"])
        #expect(layout.order.count == PanelItem.allCases.count)
        #expect(Set(layout.order) == Set(PanelItem.allCases))
        #expect(layout.order.first == .history)
        #expect(layout.hidden == [.sleep])
    }

    @Test func putsAnItemNewToThisVersionAfterItsUsualNeighbour() {
        // Saved, rearranged, by a version that didn't have the charger row.
        let saved: [PanelItem] = [
            .history, .timeLeft, .battery, .health, .chargeLimit, .temperature, .voltage, .lowPowerMode, .insights, .accessories, .sleep,
        ]
        let layout = PanelLayout(order: saved, hidden: [])
        #expect(Array(layout.order.prefix(4)) == [.history, .timeLeft, .charger, .battery])
    }

    @Test func movesUpAndDown() {
        let all = Set(PanelItem.allCases)
        var layout = PanelLayout.standard
        layout.move(.battery, to: 2, among: all)
        #expect(Array(layout.order.prefix(3)) == [.timeLeft, .charger, .battery])
        layout.move(.battery, to: 0, among: all)
        #expect(layout == .standard)
        layout.move(.battery, to: 99, among: all)
        #expect(layout.order.last == .battery)
    }

    @Test func movingLeavesItemsNotListedWhereTheyAre() {
        var layout = PanelLayout.standard
        let listed = Set(PanelItem.allCases).subtracting([.charger, .chargeLimit])
        layout.move(.health, to: 0, among: listed)
        #expect(Array(layout.order.prefix(5)) == [.health, .battery, .charger, .timeLeft, .chargeLimit])
        let before = layout
        layout.move(.charger, to: 0, among: listed)
        #expect(layout == before)
    }

    @Test func aHiddenItemComesBackWhereItWas() {
        var layout = PanelLayout.standard
        layout.setShows(.health, false)
        #expect(!layout.visible.contains(.health))
        layout.setShows(.health, true)
        #expect(layout == .standard)
    }

    @Test func presetsKeepTheOrder() {
        var layout = PanelLayout.standard
        layout.move(.lowPowerMode, to: 0, among: Set(PanelItem.allCases))
        let order = layout.order
        layout.apply(.minimal)
        #expect(layout.visible == [.lowPowerMode, .battery, .timeLeft])
        #expect(layout.preset == .minimal)
        layout.setShows(.sleep, true)
        #expect(layout.preset == nil)
        layout.apply(.everything)
        #expect(layout.order == order)
        #expect(layout.hidden.isEmpty)
    }

    @Test func groupsRowsAndSeparatesSections() {
        let blocks = PanelLayout.blocks(of: PanelItem.allCases)
        #expect(blocks.map(\.id) == ["battery", "rows-0", "insights", "accessories", "sleep", "history"])
        #expect(blocks.map(\.hasDivider) == [false, false, false, true, true, true])
    }

    @Test func aSectionAtTheTopHasNoDividerButWhatFollowsItDoes() {
        let blocks = PanelLayout.blocks(of: [.sleep, .health, .timeLeft, .battery, .history, .insights, .voltage])
        #expect(blocks.map(\.id) == ["sleep", "rows-0", "battery", "history", "insights", "rows-1"])
        #expect(blocks.map(\.hasDivider) == [false, true, false, true, false, false])
        #expect(PanelLayout.blocks(of: []).isEmpty)
    }
}
