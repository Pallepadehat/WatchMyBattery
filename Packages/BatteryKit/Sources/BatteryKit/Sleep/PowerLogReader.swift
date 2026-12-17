import Foundation

/// Reads when and why the Mac woke from macOS's power log.
///
/// macOS keeps a file a day in `/var/log/powermanagement`, for a week or so. `pmset -g log` prints them all, which takes
/// seconds of CPU time; `syslog` reads just the day and the kinds of line that matter in under a tenth of one. Neither
/// needs permission. It's still a process to run, so it's done once per sleep, after waking.
public enum PowerLogReader {
    static let folder = URL(filePath: "/var/log/powermanagement", directoryHint: .isDirectory)
    private static let syslog = "/usr/bin/syslog"
    /// A sleep longer than macOS keeps its log for only has its last days read.
    private static let maximumDays = 8

    /// The wakes and sleeps between two moments; `nil` when macOS has no log from then, or it can't be read. Blocks while
    /// it reads, so call it off the main thread.
    public static func events(from start: Date, to end: Date, calendar: Calendar = .current) -> [PowerLogEvent]? {
        let files = files(from: start, to: end, calendar: calendar).filter { FileManager.default.isReadableFile(atPath: $0.path) }
        guard !files.isEmpty else { return nil }
        var events: [PowerLogEvent] = []
        for file in files {
            let arguments = [
                "-f", file.path, "-F", "$((Time)(sec))|$(com.apple.iokit.domain)|$(batterypercentage)|$(powersource)|$(Message)",
                "-k", "Time", "ge", "\(Int(start.timeIntervalSince1970) - 1)", "-k", "com.apple.iokit.domain", "R", "^(DarkWake|Wake|Sleep)$",
            ]
            guard let output = CPUTimes.run(syslog, arguments) else { return nil }
            events += parse(String(decoding: output, as: UTF8.self))
        }
        return events.filter { $0.date <= end.addingTimeInterval(60) }
    }

    /// A file for each day the span touches: `2026.12.17.asl`.
    static func files(from start: Date, to end: Date, calendar: Calendar = .current) -> [URL] {
        var files: [URL] = []
        var day = calendar.startOfDay(for: end)
        let first = calendar.startOfDay(for: start)
        while day >= first, files.count < maximumDays {
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let name = String(format: "%04d.%02d.%02d.asl", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            files.append(folder.appending(path: name))
            guard let before = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = before
        }
        return files.reversed()
    }

    /// Its lines, as asked for above: "1797496243|DarkWake|74|AC|DarkWake from Deep Idle [CDNP] : due to …". Separate so
    /// it can be tested.
    static func parse(_ output: String) -> [PowerLogEvent] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false)
            guard fields.count == 5, let time = TimeInterval(fields[0]) else { return nil }
            let message = String(fields[4])
            let kind: PowerLogEvent.Kind
            switch fields[1] {
            case "DarkWake": kind = .darkWake
            case "Wake": kind = message.hasPrefix("DarkWake to FullWake") ? .darkToFull : .fullWake
            // "Entering DarkWake state": the screen went dark, but it's still awake.
            case "Sleep" where !message.hasPrefix("Entering DarkWake"): kind = .sleep
            default: return nil
            }
            return PowerLogEvent(
                date: Date(timeIntervalSince1970: time), kind: kind, reason: kind == .sleep ? .other : WakeReason(logMessage: message),
                level: Int(fields[2]), isPluggedIn: fields[3] == "AC")
        }
    }
}
