import Foundation

/// One mechanism that can evict a single iCloud Drive file.
public protocol EvictionBackend: Sendable {
    var name: String { get }
    func evict(_ url: URL) async throws
}

public enum EvictionError: Error, LocalizedError, Sendable, Equatable {
    case brctlFailed(exitCode: Int32, message: String)
    case launchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .brctlFailed(let exitCode, let message):
            message.isEmpty
                ? "brctl exited with status \(exitCode)."
                : "brctl exited with status \(exitCode): \(message)"
        case .launchFailed(let message):
            "Could not launch brctl: \(message)"
        }
    }
}

/// Primary backend: `/usr/bin/brctl evict <path>`.
///
/// The Foundation eviction API returned `nonEvictable` for iCloud Drive on macOS 27.2
/// (see ADR 0002), so brctl is primary until Apple changes that.
#if os(macOS)
    public struct BrctlEvictionBackend: EvictionBackend {
        public static let executableURL = URL(fileURLWithPath: "/usr/bin/brctl")

        public init() {}

        public var name: String { "brctl" }

        public var isAvailable: Bool {
            FileManager.default.isExecutableFile(atPath: Self.executableURL.path)
        }

        public func evict(_ url: URL) async throws {
            let path = url.path
            try await Task.detached(priority: .utility) {
                // stderr goes to a temp file rather than a pipe: reading a pipe only after
                // waitUntilExit deadlocks if brctl writes more than the pipe buffer.
                let errorFile = FileManager.default.temporaryDirectory
                    .appending(path: "taer-brctl-\(UUID().uuidString).err")
                _ = FileManager.default.createFile(
                    atPath: errorFile.path,
                    contents: nil,
                    attributes: [.posixPermissions: 0o600]
                )
                defer { try? FileManager.default.removeItem(at: errorFile) }

                guard let errorHandle = try? FileHandle(forWritingTo: errorFile) else {
                    throw EvictionError.launchFailed("could not create a temporary error file")
                }
                defer { try? errorHandle.close() }

                let process = Process()
                process.executableURL = Self.executableURL
                process.arguments = ["evict", path]
                process.standardOutput = FileHandle.nullDevice
                process.standardError = errorHandle

                do {
                    try process.run()
                } catch {
                    throw EvictionError.launchFailed(String(describing: error))
                }
                process.waitUntilExit()

                guard process.terminationStatus == 0 else {
                    let data = (try? Data(contentsOf: errorFile)) ?? Data()
                    let message = String(decoding: data, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    throw EvictionError.brctlFailed(
                        exitCode: process.terminationStatus,
                        message: message
                    )
                }
            }.value
        }
    }
#endif

/// Fallback backend: the Foundation FileProvider eviction API.
public struct FileManagerEvictionBackend: EvictionBackend {
    public init() {}

    public var name: String { "FileManager" }

    public func evict(_ url: URL) async throws {
        try FileManager.default.evictUbiquitousItem(at: url)
    }
}

#if os(macOS)
    public enum EvictionBackendResolver {
        /// brctl when present, otherwise the Foundation fallback.
        public static func defaultBackend() -> any EvictionBackend {
            let brctl = BrctlEvictionBackend()
            return brctl.isAvailable ? brctl : FileManagerEvictionBackend()
        }
    }
#endif
