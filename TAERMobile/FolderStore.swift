import Foundation
import Observation

struct FolderGrant: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let displayName: String
    let lastKnownPath: String
    let bookmark: Data
}

struct ResolvedFolder: Sendable, Identifiable {
    let id: UUID
    let url: URL
    let startedSecurityScope: Bool
}

/// Security-scoped folder grants chosen by the user through the document picker.
@MainActor
@Observable
final class FolderStore {
    private(set) var grants: [FolderGrant] = []

    private let fileURL: URL

    init() {
        let fileManager = FileManager.default
        let appSupport =
            (try? fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ))
            ?? URL(fileURLWithPath: NSHomeDirectory())
            .appending(path: "Library/Application Support", directoryHint: .isDirectory)
        let directory = appSupport.appending(path: "TAER", directoryHint: .isDirectory)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appending(path: "folders.json")
        load()
    }

    func add(_ urls: [URL]) throws {
        var updated = grants
        for url in urls {
            let normalized = url.standardizedFileURL.path
            if updated.contains(where: { $0.lastKnownPath == normalized }) { continue }

            let started = url.startAccessingSecurityScopedResource()
            defer {
                if started { url.stopAccessingSecurityScopedResource() }
            }
            let bookmark = try url.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            let displayName =
                url.lastPathComponent == "com~apple~CloudDocs"
                ? "iCloud Drive"
                : url.lastPathComponent
            updated.append(
                FolderGrant(
                    id: UUID(),
                    displayName: displayName,
                    lastKnownPath: normalized,
                    bookmark: bookmark
                )
            )
        }
        grants = updated
        try save()
    }

    func remove(_ id: UUID) {
        grants.removeAll { $0.id == id }
        try? save()
    }

    #if DEBUG
        /// In-memory demo folders for App Store screenshots; never persisted.
        func setSnapshotGrants(_ names: [String]) {
            grants = names.map {
                FolderGrant(id: UUID(), displayName: $0, lastKnownPath: "", bookmark: Data())
            }
        }
    #endif

    /// Resolves stored bookmarks and starts security-scoped access for each. The caller owns
    /// stopping access via `stopAccess`.
    func resolveAll() -> (folders: [ResolvedFolder], failures: [String]) {
        var folders: [ResolvedFolder] = []
        var failures: [String] = []
        for grant in grants {
            do {
                var isStale = false
                let url = try URL(
                    resolvingBookmarkData: grant.bookmark,
                    options: [],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )
                let started = url.startAccessingSecurityScopedResource()
                folders.append(
                    ResolvedFolder(id: grant.id, url: url, startedSecurityScope: started)
                )
                if isStale {
                    failures.append(
                        "“\(grant.displayName)” has a stale bookmark. Remove and re-add the folder."
                    )
                }
            } catch {
                failures.append("“\(grant.displayName)”: \(error.localizedDescription)")
            }
        }
        return (folders, failures)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        grants = (try? JSONDecoder().decode([FolderGrant].self, from: data)) ?? []
    }

    private func save() throws {
        try JSONEncoder().encode(grants).write(to: fileURL, options: .atomic)
    }
}
