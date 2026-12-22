import Foundation

/// Launch arguments that work in every build, Release included, for the
/// end-to-end checks in `scripts/e2e.swift`, which have to measure the app
/// as people run it.
nonisolated enum LaunchOptions {
    /// `--isolated <folder>`: runs without touching anything the real app
    /// keeps, so it can run next to it. Settings start from the defaults and
    /// live in their own domain, the history is kept in `folder`, Sparkle
    /// stays off, the keyboard shortcut isn't registered, and the menu bar
    /// icon keeps its own position.
    static let isolatedFolder: URL? = value(after: "--isolated").map { URL(fileURLWithPath: $0, isDirectory: true) }

    /// Where the app keeps its files: `~/Library/Application Support/WatchMyBattery`, or the folder of an isolated run.
    static var supportFolder: URL? {
        isolatedFolder
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appending(path: "WatchMyBattery")
    }

    static var isIsolated: Bool { isolatedFolder != nil }

    /// Settings for an isolated run, cleared at launch, so every run starts the same.
    static let isolatedDefaultsDomain = "com.pallepadehat.WatchMyBattery.isolated"

    /// `--show-panel`: opens the panel right away.
    static let showsPanel = contains("--show-panel")

    /// An isolated run's panel stays open through clicks elsewhere, so using the Mac while the end-to-end checks
    /// measure it doesn't close it, which would measure an app doing nothing. Its icon and Escape still close it.
    static var keepsPanelOpen: Bool { showsPanel && isIsolated }

    /// `--pretend-charging`: the battery charging at 62%, to see (or measure) the charging animation on any battery.
    /// Debug builds always understand it; Release builds only in an isolated run, so it can't end up in real use.
    static let pretendsCharging = isolatedFlag("--pretend-charging")

    /// `--pretend-holding`: plugged in and held at an 80% limit, the state a Mac on a desk spends most of its day in.
    static let pretendsHolding = isolatedFlag("--pretend-holding")

    /// A made-up battery, charging or holding, kept out of the history.
    static var pretendsBattery: Bool { pretendsCharging || pretendsHolding }

    /// `--pretend-accessories`: AirPods Pro and the Magic Keyboard, Mouse and Trackpad, instead of what's connected.
    /// Like `--pretend-charging`, Release builds only understand it in an isolated run.
    static let pretendsAccessories = isolatedFlag("--pretend-accessories")

    /// `--pretend-history`: four months of made-up history instead of the real one, kept in memory, for working on
    /// Settings › History. Debug builds only. With `--isolated`, Settings keeps a year of it, so every period shows.
    static let pretendsHistory: Bool = {
        #if DEBUG
            return contains("--pretend-history")
        #else
            return false
        #endif
    }()

    /// `--pretend-present` and `--pretend-away`: someone using the Mac, or nobody for a long while, whatever the
    /// keyboard and mouse say, so the end-to-end checks measure the animation, and that it stops, the same every run.
    /// Release builds only understand them in an isolated run.
    static let pretendsPresent = isolatedFlag("--pretend-present")
    static let pretendsAway = isolatedFlag("--pretend-away")

    // MARK: - Reading the command line

    /// Whether `flag` was passed.
    static func contains(_ flag: String) -> Bool {
        CommandLine.arguments.contains(flag)
    }

    /// The argument after `flag` (`--settings-pane updates` → "updates"); `nil` without one.
    static func value(after flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    /// A flag Debug builds always understand, and Release builds only in an isolated run.
    private static func isolatedFlag(_ flag: String) -> Bool {
        #if DEBUG
            return contains(flag)
        #else
            return isIsolated && contains(flag)
        #endif
    }
}
