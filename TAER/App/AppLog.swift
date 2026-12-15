import Foundation

@MainActor
enum AppLog {
    static let url = URL(fileURLWithPath: NSHomeDirectory())
        .appending(path: "Library/Logs/TAER.log")

    static func append(_ message: String) {
        ensureExists()
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
    }

    /// Creates the log when missing. Never truncates an existing log: `createFile` with
    /// nil contents would erase it on every append.
    static func ensureExists() {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        _ = FileManager.default.createFile(
            atPath: url.path,
            contents: nil,
            attributes: [.posixPermissions: 0o600]
        )
    }
}
