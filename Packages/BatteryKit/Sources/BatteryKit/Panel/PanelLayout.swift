import Foundation

/// One thing the panel shows, that can be moved and hidden on its own. The raw values are what's saved, so they stay
/// as they are; the order of the cases is the order the panel starts in.
public enum PanelItem: String, CaseIterable, Sendable, Identifiable {
    /// The big battery with its slices.
    case battery
    /// The time left, and the charge bar while plugged in.
    case timeLeft
    case charger
    case health
    case chargeLimit
    case temperature
    case voltage
    case lowPowerMode
    /// The cards: the insights, and whatever else the panel has something to say about.
    case insights
    case accessories
    case sleep
    case history

    public var id: Self { self }

    /// How an item sits in the panel, which decides the space and the lines around it.
    public enum Kind: Sendable {
        case gauge
        /// A label and its value on one line.
        case row
        case cards
        /// A titled group, with a line above it.
        case section
    }

    public var kind: Kind {
        switch self {
        case .battery: .gauge
        case .timeLeft, .charger, .health, .chargeLimit, .temperature, .voltage, .lowPowerMode: .row
        case .insights: .cards
        case .accessories, .sleep, .history: .section
        }
    }
}

/// What the panel shows, and in which order.
///
/// `order` always holds every item exactly once, hidden ones too, so an item shown again comes back where it was.
public struct PanelLayout: Sendable, Equatable {
    public private(set) var order: [PanelItem]
    public private(set) var hidden: Set<PanelItem>

    /// Everything, in the order the panel comes in.
    public static let standard = PanelLayout(order: PanelItem.allCases, hidden: [])

    /// Repairs `order` where needed: repeats are dropped, and missing items go in after the one they follow by default.
    public init(order: [PanelItem], hidden: Set<PanelItem>) {
        var seen: Set<PanelItem> = []
        var complete = order.filter { seen.insert($0).inserted }
        var previous: PanelItem?
        for item in PanelItem.allCases {
            if !seen.contains(item) {
                let index = previous.flatMap { complete.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                complete.insert(item, at: index)
            }
            previous = item
        }
        self.order = complete
        self.hidden = hidden
    }

    /// From what was saved. Names this version doesn't know (from a newer one, say) are left out.
    public init(savedOrder: [String], savedHidden: [String]) {
        self.init(order: savedOrder.compactMap(PanelItem.init), hidden: Set(savedHidden.compactMap(PanelItem.init)))
    }

    public var savedOrder: [String] { order.map(\.rawValue) }
    public var savedHidden: [String] { order.filter(hidden.contains).map(\.rawValue) }

    /// The items that aren't hidden, in order.
    public var visible: [PanelItem] { order.filter { !hidden.contains($0) } }

    public func shows(_ item: PanelItem) -> Bool { !hidden.contains(item) }

    public mutating func setShows(_ item: PanelItem, _ isShown: Bool) {
        if isShown { hidden.remove(item) } else { hidden.insert(item) }
    }

    /// Shows the parts of features that were just turned on, where all of them were hidden: turning one on has to show.
    public mutating func reveal(_ features: [AppFeature]) {
        for feature in features where feature.panelItems.isSubset(of: hidden) { hidden.subtract(feature.panelItems) }
    }

    /// Moves `item` to `index` among `listed`, the items being edited. Those left out of the list (what this Mac
    /// doesn't have, say) keep their places.
    public mutating func move(_ item: PanelItem, to index: Int, among listed: Set<PanelItem>) {
        var moved = order.filter(listed.contains)
        guard let current = moved.firstIndex(of: item) else { return }
        moved.remove(at: current)
        moved.insert(item, at: min(max(index, 0), moved.count))
        var next = moved.makeIterator()
        order = order.map { listed.contains($0) ? next.next() ?? $0 : $0 }
    }

    // MARK: - Presets

    /// A choice of what to show, made in one go. It leaves the order alone.
    public enum Preset: String, CaseIterable, Sendable, Identifiable {
        case minimal
        case everything

        public var id: Self { self }

        var hidden: Set<PanelItem> {
            switch self {
            case .minimal: Set(PanelItem.allCases).subtracting([.battery, .timeLeft, .lowPowerMode])
            case .everything: []
            }
        }
    }

    /// The preset this matches; `nil` for a choice of one's own.
    public var preset: Preset? { Preset.allCases.first { $0.hidden == hidden } }

    public mutating func apply(_ preset: Preset) { hidden = preset.hidden }

    // MARK: - Blocks

    /// Items laid out together: rows that follow each other share one rhythm, anything else stands alone.
    public struct Block: Sendable, Equatable, Identifiable {
        /// Stable while rows come and go within it, so they animate rather than the block being replaced.
        public let id: String
        public let kind: PanelItem.Kind
        public internal(set) var items: [PanelItem]
        /// A line above it: before every section, and after one, to say where it ends. Never at the very top, nor
        /// above the cards, whose background sets them apart.
        public let hasDivider: Bool
    }

    public static func blocks(of items: [PanelItem]) -> [Block] {
        var blocks: [Block] = []
        var rowBlocks = 0
        for item in items {
            let previous = blocks.last?.kind
            if item.kind == .row, previous == .row {
                blocks[blocks.count - 1].items.append(item)
                continue
            }
            let hasDivider = previous != nil && (item.kind == .section || (previous == .section && item.kind != .cards))
            let id = item.kind == .row ? "rows-\(rowBlocks)" : item.rawValue
            if item.kind == .row { rowBlocks += 1 }
            blocks.append(Block(id: id, kind: item.kind, items: [item], hasDivider: hasDivider))
        }
        return blocks
    }
}
