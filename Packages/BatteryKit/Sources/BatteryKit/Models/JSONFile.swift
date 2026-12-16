import Foundation

/// Small values kept on disk as JSON.
enum JSONFile {
    /// What `url` holds; `nil` when there's no such file, or it can't be read as a `Value`.
    static func load<Value: Decodable>(_ type: Value.Type = Value.self, from url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Replaces the file in one go, making its folder if it isn't there yet.
    static func save(_ value: some Encodable, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
