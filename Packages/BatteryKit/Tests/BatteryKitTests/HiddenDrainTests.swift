import Foundation
import Testing

@testable import BatteryKit

/// 0.8.0's hidden drain: helpers and who installed them, wakeups, what keeps the Mac awake, and the drain at rest.
struct HiddenDrainTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    private let calendar = HiddenDrainTests.utc
    private let noon = Date(timeIntervalSince1970: 1_797_508_800)

    // MARK: - Who installed it

    private let catalog = HelperCatalog(
        jobs: [
            LaunchJob(
                label: "com.google.keystone.agent",
                command: ["/Users/me/Library/Google/GoogleSoftwareUpdate/Updater.app/Contents/MacOS/Updater", "-runMode", "ifneeded"]),
            LaunchJob(label: "com.docker.vmnetd", command: ["/Library/PrivilegedHelperTools/com.docker.vmnetd"], isDaemon: true),
            LaunchJob(label: "com.adobe.sync", command: ["/Library/Adobe/Sync"], associatedBundleIdentifiers: ["com.adobe.Photoshop"]),
            LaunchJob(label: "dev.someone.server", command: ["/usr/local/bin/server"]),
            LaunchJob(label: "com.tool.agent", command: ["/Library/Tool/run", "/Applications/Tool.app/Contents/Resources/job"]),
        ],
        apps: [
            InstalledAppInfo(name: "Google Chrome", bundleIdentifier: "com.google.Chrome", path: "/Applications/Google Chrome.app"),
            InstalledAppInfo(name: "Docker", bundleIdentifier: "com.docker.docker", path: "/Applications/Docker.app"),
            InstalledAppInfo(name: "Photoshop", bundleIdentifier: "com.adobe.Photoshop", path: "/Applications/Photoshop.app"),
            InstalledAppInfo(name: "Lightroom", bundleIdentifier: "com.adobe.Lightroom", path: "/Applications/Lightroom.app"),
            InstalledAppInfo(name: "Tool", bundleIdentifier: "org.other.Tool", path: "/Applications/Tool.app"),
        ])

    @Test func namesTheAppThatInstalledIt() {
        let inside = catalog.origin(ofProgramAt: "/Applications/Docker.app/Contents/Library/LoginItems/Login.app/Contents/MacOS/Login")
        #expect(inside == HelperOrigin(kind: .appHelper, appName: "Docker", appBundleIdentifier: "com.docker.docker"))

        let updater = catalog.origin(ofProgramAt: "/Users/me/Library/Google/GoogleSoftwareUpdate/Updater.app/Contents/MacOS/Updater")
        #expect(updater.kind == .launchAgent)
        #expect(updater.appName == "Google Chrome")
        #expect(updater.label == "com.google.keystone.agent")

        let daemon = catalog.origin(ofProgramAt: "/Library/PrivilegedHelperTools/com.docker.vmnetd")
        #expect(daemon.kind == .launchDaemon)
        #expect(daemon.appName == "Docker")

        // Two of Adobe's are installed, but the agent says which is its own.
        #expect(catalog.origin(ofProgramAt: "/Library/Adobe/Sync").appName == "Photoshop")
        // Nothing in common but what it runs.
        #expect(catalog.origin(ofProgramAt: "/Library/Tool/run").appName == "Tool")
    }

    @Test func aSystemExtensionIsNamedForItsApp() {
        let path = "/Library/SystemExtensions/83944D22/com.docker.network-extension.systemextension/Contents/MacOS/com.docker.network-extension"
        #expect(catalog.origin(ofProgramAt: path) == HelperOrigin(kind: .program, appName: "Docker", appBundleIdentifier: "com.docker.docker"))
    }

    @Test func saysNothingRatherThanGuess() {
        #expect(catalog.origin(ofProgramAt: "/usr/local/bin/server") == HelperOrigin(kind: .launchAgent, label: "dev.someone.server"))
        #expect(catalog.origin(ofProgramAt: "/opt/homebrew/bin/ollama") == HelperOrigin(kind: .program))
        // Either of Adobe's could have installed this one.
        var unsure = catalog
        unsure.jobs = [LaunchJob(label: "com.adobe.other", command: ["/Library/Adobe/Other"])]
        #expect(unsure.origin(ofProgramAt: "/Library/Adobe/Other").appName == nil)
        // An app that isn't with the others still has a name.
        #expect(catalog.origin(ofProgramAt: "/Users/me/Library/Thing/Agent.app/Contents/MacOS/Agent").appName == "Agent")
    }

    /// Two servers of yours, both run by Node: told apart by what they run.
    @Test func agentsSharingAnInterpreterAreToldApart() {
        let node = "/opt/homebrew/Cellar/node/26/bin/node"
        let shared = HelperCatalog(jobs: [
            LaunchJob(label: "a.b.one", command: ["/opt/homebrew/bin/node", "/srv/one.js"]),
            LaunchJob(label: "a.b.two", command: ["/opt/homebrew/bin/node", "/srv/two.js"]),
        ])
        #expect(shared.origin(ofProgramAt: node, arguments: ["/opt/homebrew/bin/node", "/srv/two.js"]).label == "a.b.two")
        #expect(shared.origin(ofProgramAt: "/opt/homebrew/bin/node").label == nil, "It could be either")
        let one = HiddenDrainLog.Program(name: "one", path: node, origin: HelperOrigin(kind: .launchAgent))
        let two = HiddenDrainLog.Program(name: "two", path: node, origin: HelperOrigin(kind: .launchAgent))
        #expect(one.key != two.key)
    }

    @Test func makersOnCodeHostsAreTheirOwn() {
        #expect(HelperCatalog.maker(of: "com.google.keystone.agent") == "com.google")
        #expect(HelperCatalog.maker(of: "io.github.someone.tool") == "io.github.someone")
        #expect(HelperCatalog.maker(of: "io.github.tool") == nil)
        #expect(HelperCatalog.maker(of: "tool") == nil)
    }

    @Test func readsALaunchAgent() throws {
        let job = try #require(
            LaunchJob(
                propertyList: ["Label": "a.b.c", "ProgramArguments": ["/bin/x", "-v"], "AssociatedBundleIdentifiers": "a.b.App"], isDaemon: false))
        #expect(job == LaunchJob(label: "a.b.c", command: ["/bin/x", "-v"], associatedBundleIdentifiers: ["a.b.App"]))
        #expect(LaunchJob(propertyList: ["Program": "/bin/x"], isDaemon: false) == nil)
    }

    // MARK: - The log

    private func app(_ name: String, joules: Double = 30, seconds: Double = 300, wakeups: Int? = 300) -> HiddenDrainLog.Program {
        .init(name: name, bundleIdentifier: "com.\(name)", joules: joules, seconds: seconds, wakeups: wakeups)
    }

    private func helper(_ name: String, joules: Double, wakeups: Int? = 0) -> HiddenDrainLog.Program {
        .init(name: name, path: "/Library/\(name)", origin: HelperOrigin(kind: .launchAgent), joules: joules, seconds: 300, wakeups: wakeups)
    }

    @Test func ranksHelpersAndWakeups() {
        var log = HiddenDrainLog()
        for index in 0..<3 {
            log.record(
                [app("Chatty", wakeups: 15_000), app("Quiet", wakeups: 600), helper("Small", joules: 5), helper("Big", joules: 50, wakeups: nil)],
                at: noon.addingTimeInterval(Double(index) * 300), calendar: calendar)
        }
        let report = log.report(days: 7, now: noon, calendar: calendar)
        #expect(report.helpers.map(\.name) == ["Big", "Small"])
        #expect(report.helpers[0].joules == 150)
        #expect(report.helpers[0].wakeupsPerSecond == nil)
        #expect(report.byWakeups.map(\.name) == ["Chatty", "Quiet"])
        #expect(report.byWakeups[0].wakeupsPerSecond == 50)
        #expect(report.byWakeups.map(\.isRestless) == [true, false])
    }

    @Test func aBusyAppIsntRestless() {
        #expect(!app("Busy", joules: 1200, seconds: 1200, wakeups: 100_000).isRestless)
        #expect(app("Idle", joules: 60, seconds: 1200, wakeups: 100_000).isRestless)
        // A minute of it says nothing yet.
        #expect(!app("New", joules: 1, seconds: 60, wakeups: 10_000).isRestless)
    }

    @Test func copiesShareTheirTime() throws {
        var log = HiddenDrainLog()
        log.record([app("Twin", joules: 10, wakeups: 100), app("Twin", joules: 20, wakeups: 200)], at: noon, calendar: calendar)
        let program = try #require(log.days.first?.programs.first)
        #expect(log.days[0].programs.count == 1)
        #expect(program.joules == 30)
        #expect(program.wakeups == 300)
        #expect(program.seconds == 300)
    }

    @Test func keepsAMonthAndOnlyWhatMatters() {
        var log = HiddenDrainLog()
        for day in 0..<40 {
            let programs = (0..<80).map { helper("h\($0)", joules: Double($0), wakeups: $0 == 1 ? 90_000 : 0) }
            log.record(programs, at: noon.addingTimeInterval(Double(day) * 86_400), calendar: calendar)
        }
        #expect(log.days.count == HiddenDrainLog.retentionDays + 1)
        let past = log.days[0].programs
        #expect(past.count <= HiddenDrainLog.keptByEnergy + HiddenDrainLog.keptByWakeups)
        #expect(past.contains { $0.name == "h79" })
        #expect(past.contains { $0.name == "h1" }, "It barely uses energy, but wakes the processor the most")
        #expect(log.days.last?.programs.count == 80)
    }

    @Test func reportsOnlyThePeriod() {
        var log = HiddenDrainLog()
        for day in 0..<10 {
            log.record(awake: [.init(key: "a", name: "A", seconds: 3600)], at: noon.addingTimeInterval(Double(day) * 86_400), calendar: calendar)
        }
        let end = noon.addingTimeInterval(9 * 86_400)
        #expect(log.report(days: 7, now: end, calendar: calendar).awake.first?.seconds == 25_200)
        #expect(log.report(days: 1, now: end, calendar: calendar).awake.first?.seconds == 3600)
    }

    @Test func survivesTheDisk() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "hidden-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var log = HiddenDrainLog()
        log.record([app("A"), helper("B", joules: 4)], at: noon, calendar: calendar)
        log.record(awake: [.init(key: "a", name: "A", seconds: 60)], at: noon, calendar: calendar)
        log.record(RestUse(seconds: 3600, points: 1), in: .lidClosed, at: noon, calendar: calendar)
        try log.save(to: url)
        #expect(HiddenDrainLog.load(from: url) == log)
        #expect(HiddenDrainLog.load(from: url.appending(path: "missing")).isEmpty)
    }

    // MARK: - Keeping the Mac awake

    @Test func followsAnAppKeepingTheMacAwake() {
        var tracker = AwakeTracker()
        func look(_ minute: Double, awake: Double = 300, since: Double? = 2) -> [String: TimeInterval] {
            let date = noon.addingTimeInterval(minute * 60)
            let holders = since.map { [AwakeTracker.Holder(key: "z", name: "Zoom", since: noon.addingTimeInterval($0 * 60))] } ?? []
            return tracker.note(holders, awake: awake, at: date)
        }
        // It began two minutes in: three minutes of the first five.
        #expect(look(5) == ["z": 180])
        #expect(look(10) == ["z": 300])
        // Let go and asked again since: it has still gone on.
        #expect(look(15, since: 14) == ["z": 300])
        // An hour later, of which the Mac slept all but a minute.
        #expect(look(75, awake: 60) == ["z": 60])
        #expect(tracker.holds["z"]?.seconds == 840)
        #expect(tracker.overdue(after: 900).isEmpty)
        #expect(tracker.overdue(after: 800).map(\.key) == ["z"])
        tracker.markReported("z")
        _ = look(80)
        #expect(tracker.overdue(after: 800).isEmpty)
        // Let go for good, then again: that's a new one.
        #expect(look(85, since: nil).isEmpty)
        #expect(look(90, since: 88) == ["z": 120])
        #expect(tracker.holds["z"]?.seconds == 120)
    }

    // MARK: - Drain at rest

    @Test func creditsEachStretchToWhatTheMacWasDoing() throws {
        var tracker = RestTracker()
        func note(_ state: RestState, _ level: Double, hour: Double, pluggedIn: Bool = false) -> (state: RestState, use: RestUse)? {
            tracker.note(state, level: level, isPluggedIn: pluggedIn, at: noon.addingTimeInterval(hour * 3600))
        }
        #expect(note(.inUse, 80, hour: 0) == nil)
        let used = try #require(note(.displayOff, 70, hour: 1))
        #expect(used.state == .inUse && used.use == RestUse(seconds: 3600, points: 10))
        let dark = try #require(note(.lidClosed, 69.5, hour: 1.5))
        #expect(dark.state == .displayOff && dark.use.perHour == 1)
        let closed = try #require(note(.inUse, 65.5, hour: 9.5))
        #expect(closed.state == .lidClosed && closed.use.perHour == 0.5)
        // Charged somewhere in between.
        #expect(note(.inUse, 80, hour: 10) == nil)
        // Plugged in a moment after the last look: it was on battery until then.
        #expect(note(.inUse, 79.5, hour: 10.1, pluggedIn: true)?.use.points == 0.5)
        // On the adapter.
        #expect(note(.inUse, 79, hour: 11) == nil)
        // Slept, and woke on the adapter: no telling.
        #expect(note(.inUse, 79, hour: 15, pluggedIn: true) == nil)
    }

    @Test func comparesRestWithUse() throws {
        var log = HiddenDrainLog()
        log.record(RestUse(seconds: 3600, points: 10), in: .inUse, at: noon, calendar: calendar)
        log.record(RestUse(seconds: 7200, points: 1), in: .lidClosed, at: noon, calendar: calendar)
        log.record(RestUse(seconds: 60, points: 1), in: .displayOff, at: noon, calendar: calendar)
        let report = log.report(days: 1, now: noon, calendar: calendar)
        #expect(report.timesSlower(in: .lidClosed) == 20)
        #expect(report.timesSlower(in: .displayOff) == nil, "A minute says nothing")
    }

    @Test func anExternalDisplayIsUse() {
        #expect(RestState(isDisplayOn: true, isLidClosed: true) == .inUse)
        #expect(RestState(isDisplayOn: false, isLidClosed: true) == .lidClosed)
        #expect(RestState(isDisplayOn: false, isLidClosed: false) == .displayOff)
    }

    @Test func readsTheLevelWhereverItIs() {
        #expect(RestReader.level(fromRegistry: ["BatteryData": ["AppleRawCurrentCapacity": 3900, "AppleRawMaxCapacity": 5200]]) == 75)
        #expect(RestReader.level(fromRegistry: ["AppleRawCurrentCapacity": 2600, "AppleRawMaxCapacity": 5200]) == 50)
        #expect(RestReader.level(fromRegistry: [:]) == nil)
    }
}
