import Foundation

/// Where a background program came from: the app that installed it, and what starts it.
public struct HelperOrigin: Codable, Sendable, Equatable {
    /// What starts it.
    public enum Kind: String, Codable, Sendable {
        /// A property list in a `LaunchAgents` folder: macOS starts it when you log in, or on a schedule.
        case launchAgent
        /// The same for the whole Mac, running as an administrator.
        case launchDaemon
        /// Part of an app, which asked macOS to run it.
        case appHelper
        /// Running by itself, with nothing to say what started it.
        case program
    }

    public var kind: Kind
    /// The app that installed it; `nil` when nothing says.
    public var appName: String?
    public var appBundleIdentifier: String?
    /// launchd's name for it ("com.google.keystone.agent").
    public var label: String?

    public init(kind: Kind, appName: String? = nil, appBundleIdentifier: String? = nil, label: String? = nil) {
        self.kind = kind
        self.appName = appName
        self.appBundleIdentifier = appBundleIdentifier
        self.label = label
    }
}

/// A launch agent or daemon, from its property list.
public struct LaunchJob: Sendable, Equatable {
    public var label: String
    /// Its program and arguments, in full.
    public var command: [String]
    /// The apps it says it belongs to, which is also what System Settings › Login Items goes by.
    public var associatedBundleIdentifiers: [String]
    public var isDaemon: Bool

    public init(label: String, command: [String], associatedBundleIdentifiers: [String] = [], isDaemon: Bool = false) {
        self.label = label
        self.command = command
        self.associatedBundleIdentifiers = associatedBundleIdentifiers
        self.isDaemon = isDaemon
    }

    public init?(propertyList: [String: Any], isDaemon: Bool) {
        guard let label = propertyList["Label"] as? String else { return nil }
        let program = propertyList["Program"] as? String
        let arguments = propertyList["ProgramArguments"] as? [String] ?? []
        // Either one app or a list of them.
        let associated = propertyList["AssociatedBundleIdentifiers"]
        self.init(
            label: label, command: [program].compactMap(\.self) + arguments,
            associatedBundleIdentifiers: associated as? [String] ?? (associated as? String).map { [$0] } ?? [], isDaemon: isDaemon)
    }
}

/// An app on this Mac, for telling which one a helper belongs to.
public struct InstalledAppInfo: Sendable, Equatable {
    public var name: String
    public var bundleIdentifier: String
    public var path: String

    public init(name: String, bundleIdentifier: String, path: String) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.path = path
    }
}

/// Works out which app installed a background program, from the launch agents and the apps on this Mac.
public struct HelperCatalog: Sendable {
    public var jobs: [LaunchJob]
    public var apps: [InstalledAppInfo]

    public init(jobs: [LaunchJob] = [], apps: [InstalledAppInfo] = []) {
        self.jobs = jobs
        self.apps = apps
    }

    /// The origin of the program at `path`, surest sign first: the app its launch agent names, the app it lives inside, the app
    /// its launch agent runs something from, and last an app by the same maker (`com.google.keystone.agent` and
    /// `com.google.Chrome`), if there's only one it could be. Otherwise it's left unsaid rather than guessed.
    public func origin(ofProgramAt path: String, arguments: [String] = []) -> HelperOrigin {
        let job = job(running: path, arguments: arguments)
        let enclosing = Self.enclosingApp(of: path)
        let kind: HelperOrigin.Kind = job.map { $0.isDaemon ? .launchDaemon : .launchAgent } ?? (enclosing != nil ? .appHelper : .program)

        func found(_ app: InstalledAppInfo?) -> HelperOrigin {
            HelperOrigin(kind: kind, appName: app?.name, appBundleIdentifier: app?.bundleIdentifier, label: job?.label)
        }
        for identifier in job?.associatedBundleIdentifiers ?? [] {
            if let app = app(withIdentifier: identifier) { return found(app) }
        }
        let paths = [path] + (job?.command ?? [])
        for bundle in paths.compactMap(Self.enclosingApp) {
            if let app = apps.first(where: { $0.path == bundle }) { return found(app) }
        }
        // Privileged helpers and system extensions are named for their identifier too.
        let executable = path.split(separator: "/").last.map(String.init)
        let identifiers = [job?.label].compactMap(\.self) + (job?.associatedBundleIdentifiers ?? []) + [executable].compactMap(\.self)
        for identifier in identifiers {
            if let app = appByTheSameMaker(as: identifier) { return found(app) }
        }
        // Inside an app that isn't with the others (an updater in Application Support): that's at least a name.
        if let enclosing {
            let name = enclosing.split(separator: "/").last.map { String($0.dropLast(".app".count)) }
            return HelperOrigin(kind: kind, appName: name, label: job?.label)
        }
        return found(nil)
    }

    /// The agent or daemon that runs it: the one with the same command line, or the only one that runs this program. Several
    /// can share one, such as Node.
    public func job(running path: String, arguments: [String] = []) -> LaunchJob? {
        if !arguments.isEmpty, let same = jobs.first(where: { Array($0.command.suffix(arguments.count)) == arguments }) { return same }
        let candidates = jobs.filter { $0.command.first == path }
        if candidates.count == 1 { return candidates[0] }
        return candidates.isEmpty ? jobs.first { $0.command.contains(path) } : nil
    }

    private func app(withIdentifier identifier: String) -> InstalledAppInfo? {
        apps.first { $0.bundleIdentifier.caseInsensitiveCompare(identifier) == .orderedSame }
    }

    private func appByTheSameMaker(as identifier: String) -> InstalledAppInfo? {
        guard let maker = Self.maker(of: identifier) else { return nil }
        let theirs = apps.filter { Self.maker(of: $0.bundleIdentifier) == maker }
        return theirs.count == 1 ? theirs.first : nil
    }

    /// "com.google" for "com.google.keystone.agent". Identifiers at a code host name their maker one part further in:
    /// "io.github.someone".
    static func maker(of identifier: String) -> String? {
        let parts = identifier.lowercased().split(separator: ".").map(String.init)
        guard parts.count >= 3 else { return nil }
        let isHosted = ["github", "gitlab"].contains(parts[1])
        guard isHosted else { return parts.prefix(2).joined(separator: ".") }
        return parts.count >= 4 ? parts.prefix(3).joined(separator: ".") : nil
    }

    /// `/Applications/Foo.app/Contents/Library/LoginItems/Bar.app/…` → `/Applications/Foo.app`: the outermost app.
    public static func enclosingApp(of path: String) -> String? {
        path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
    }
}
