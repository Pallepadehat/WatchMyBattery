import Foundation

/// Runs the command-line tools that come with macOS.
nonisolated enum CommandLineTool {
    struct Output: Sendable {
        let status: Int32
        /// What it wrote, to standard output and standard error both.
        let text: String
    }

    /// Runs a tool and waits for it, on a queue of its own so nothing else is held up. Throws when it can't be started.
    static func run(_ path: String, _ arguments: [String]) async throws -> Output {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result { try runAndWait(path, arguments) })
            }
        }
    }

    private static func runAndWait(_ path: String, _ arguments: [String]) throws -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        // Read to the end before waiting: a full pipe would otherwise keep the tool from exiting.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Output(status: process.terminationStatus, text: String(decoding: data, as: UTF8.self))
    }
}
