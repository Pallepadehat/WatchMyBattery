import Foundation
import SwiftData

// The rows `HistoryStore` keeps on disk, by the names of their current version.

typealias StoredLevel = HistorySchemaV1.StoredLevel
typealias StoredSample = HistorySchemaV1.StoredSample
typealias StoredHour = HistorySchemaV1.StoredHour
typealias StoredApp = HistorySchemaV1.StoredApp
typealias StoredMarker = HistorySchemaV1.StoredMarker

/// The first version of the store, from 0.2.5. A later version goes next to it, with a stage in
/// ``HistoryMigrationPlan`` to bring the old one along.
enum HistorySchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [StoredLevel.self, StoredSample.self, StoredHour.self, StoredApp.self, StoredMarker.self]
    }

    /// A level reading from the last day.
    @Model final class StoredLevel {
        var date: Date
        var percentage: Int
        var isPluggedIn: Bool

        init(_ point: BatteryHistory.LevelPoint) {
            date = point.date
            percentage = point.percentage
            isPluggedIn = point.isPluggedIn
        }

        var point: BatteryHistory.LevelPoint { .init(date: date, percentage: percentage, isPluggedIn: isPluggedIn) }
    }

    /// An energy sample from the last day.
    @Model final class StoredSample {
        var date: Date
        var seconds: Double
        var joules: [String: Double]
        var systemWatts: Double?

        init(_ sample: BatteryHistory.EnergySample) {
            date = sample.date
            seconds = sample.seconds
            joules = sample.joules
            systemWatts = sample.systemWatts
        }

        var sample: BatteryHistory.EnergySample { .init(date: date, seconds: seconds, joules: joules, systemWatts: systemWatts) }
    }

    /// One hour of the last two weeks.
    @Model final class StoredHour {
        @Attribute(.unique) var start: Date
        var batterySeconds: Double
        var drained: Int
        var sampledSeconds: Double
        var systemJoules: Double
        var measuredSeconds: Double
        var appJoules: [String: Double]

        init(_ hour: UsageProfile.Hour) {
            start = hour.start
            batterySeconds = hour.batterySeconds
            drained = hour.drained
            sampledSeconds = hour.sampledSeconds
            systemJoules = hour.systemJoules
            measuredSeconds = hour.measuredSeconds
            appJoules = hour.appJoules
        }

        func update(_ hour: UsageProfile.Hour) {
            batterySeconds = hour.batterySeconds
            drained = hour.drained
            sampledSeconds = hour.sampledSeconds
            systemJoules = hour.systemJoules
            measuredSeconds = hour.measuredSeconds
            appJoules = hour.appJoules
        }

        var hour: UsageProfile.Hour {
            .init(
                start: start, batterySeconds: batterySeconds, drained: drained, sampledSeconds: sampledSeconds, systemJoules: systemJoules,
                measuredSeconds: measuredSeconds, appJoules: appJoules)
        }
    }

    /// An app seen in the last two weeks.
    @Model final class StoredApp {
        @Attribute(.unique) var key: String
        var name: String
        var bundleIdentifier: String?
        var firstSeen: Date
        var lastSeen: Date
        var notifiedAsNew: Date?
        var dismissedAsNew: Date?

        init(key: String, app: UsageProfile.App) {
            self.key = key
            name = app.identity.name
            bundleIdentifier = app.identity.bundleIdentifier
            firstSeen = app.firstSeen
            lastSeen = app.lastSeen
            notifiedAsNew = app.notifiedAsNew
            dismissedAsNew = app.dismissedAsNew
        }

        func update(_ app: UsageProfile.App) {
            name = app.identity.name
            bundleIdentifier = app.identity.bundleIdentifier
            firstSeen = app.firstSeen
            lastSeen = app.lastSeen
            notifiedAsNew = app.notifiedAsNew
            dismissedAsNew = app.dismissedAsNew
        }

        var app: UsageProfile.App {
            .init(
                identity: .init(name: name, bundleIdentifier: bundleIdentifier), firstSeen: firstSeen, lastSeen: lastSeen,
                notifiedAsNew: notifiedAsNew, dismissedAsNew: dismissedAsNew)
        }
    }

    /// A level reading kept for a reason of its own, however old: when the Mac was last unplugged.
    @Model final class StoredMarker {
        static let unplugged = "unplugged"

        @Attribute(.unique) var name: String
        var date: Date
        var percentage: Int
        var isPluggedIn: Bool

        init(name: String, point: BatteryHistory.LevelPoint) {
            self.name = name
            date = point.date
            percentage = point.percentage
            isPluggedIn = point.isPluggedIn
        }

        func update(_ point: BatteryHistory.LevelPoint) {
            date = point.date
            percentage = point.percentage
            isPluggedIn = point.isPluggedIn
        }

        var point: BatteryHistory.LevelPoint { .init(date: date, percentage: percentage, isPluggedIn: isPluggedIn) }
    }
}

enum HistoryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [HistorySchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
