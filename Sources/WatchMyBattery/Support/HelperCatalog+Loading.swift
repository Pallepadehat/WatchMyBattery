import BatteryKit
import Foundation

extension HelperCatalog {
    /// The launch agents, launch daemons and apps on this Mac, read from their folders. Around a hundred small files, so
    /// not on the main thread, and not often.
    nonisolated static func load() -> HelperCatalog {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let agents = [home.appending(path: "Library/LaunchAgents"), URL(filePath: "/Library/LaunchAgents")].flatMap { jobs(in: $0, isDaemon: false) }
        let daemons = jobs(in: URL(filePath: "/Library/LaunchDaemons"), isDaemon: true)
        let apps = [URL(filePath: "/Applications"), home.appending(path: "Applications")].flatMap { installedApps(in: $0, depth: 1) }
        return HelperCatalog(jobs: agents + daemons, apps: apps)
    }

    nonisolated private static func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    }

    nonisolated private static func jobs(in folder: URL, isDaemon: Bool) -> [LaunchJob] {
        contents(of: folder).filter { $0.pathExtension == "plist" }.compactMap { file in
            propertyList(at: file).flatMap { LaunchJob(propertyList: $0, isDaemon: isDaemon) }
        }
    }

    /// The apps in a folder, and in the folders in it (Adobe and others keep theirs in one).
    nonisolated private static func installedApps(in folder: URL, depth: Int) -> [InstalledAppInfo] {
        contents(of: folder).flatMap { item -> [InstalledAppInfo] in
            guard item.pathExtension == "app" else { return depth > 0 && item.hasDirectoryPath ? installedApps(in: item, depth: depth - 1) : [] }
            guard let identifier = propertyList(at: item.appending(path: "Contents/Info.plist"))?["CFBundleIdentifier"] as? String else { return [] }
            let path = item.path(percentEncoded: false)
            return [
                InstalledAppInfo(
                    name: item.deletingPathExtension().lastPathComponent, bundleIdentifier: identifier,
                    path: path.hasSuffix("/") ? String(path.dropLast()) : path)
            ]
        }
    }

    nonisolated private static func propertyList(at file: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }
}
