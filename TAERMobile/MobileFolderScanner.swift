import Darwin
import Foundation
import TaerKit

/// iOS-side facts about the granted folders. Keep in sync with the equivalent macOS helpers
/// in TaerKit (CloudScanner); iOS has no last-opened data, so `lastUsed` is always nil.
nonisolated enum MobileFileProbe {
    static let keys: Set<URLResourceKey> = [
        .isRegularFileKey,
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .isPackageKey,
        .contentModificationDateKey,
        .isUbiquitousItemKey,
        .ubiquitousItemDownloadingStatusKey,
        .ubiquitousItemIsUploadedKey,
        .fileSizeKey,
    ]

    private static let packageExtensions: Set<String> = [
        "app", "framework", "bundle", "pages", "numbers", "key", "rtfd",
        "photoslibrary", "logicx", "band", "xcodeproj", "imovielibrary",
        "fcpbundle", "aep", "sparsebundle", "workflow", "scriv", "sketch",
    ]

    private static let pinnedAttribute = "com.apple.fileprovider.pinned"

    static func isPackage(_ url: URL, values: URLResourceValues) -> Bool {
        values.isPackage == true || packageExtensions.contains(url.pathExtension.lowercased())
    }

    static func isWithinRoot(_ url: URL, roots: [URL]) -> Bool {
        let path = url.standardizedFileURL.path
        return roots.contains { root in
            let rootPath = root.standardizedFileURL.path
            let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            return path == rootPath || path.hasPrefix(prefix)
        }
    }

    static func isPinned(_ url: URL, roots: [URL]) -> Bool {
        var current = url
        while true {
            if getxattr(current.path, pinnedAttribute, nil, 0, 0, 0) > 0 { return true }
            let isRoot = roots.contains {
                current.standardizedFileURL.path == $0.standardizedFileURL.path
            }
            if isRoot { break }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return false
    }

    /// Shared filtering for the scanner and the just-before-eviction validator.
    static func facts(
        for url: URL,
        values: URLResourceValues,
        roots: [URL]
    ) -> FileFacts? {
        guard values.isSymbolicLink != true else { return nil }
        let isDirectory = values.isDirectory == true
        if isDirectory && !isPackage(url, values: values) { return nil }
        guard values.isRegularFile == true || isDirectory else { return nil }
        guard values.isUbiquitousItem == true else { return nil }
        guard let modified = values.contentModificationDate else { return nil }

        let hasLocalCopy = values.ubiquitousItemDownloadingStatus.map { $0 != .notDownloaded } ?? false
        return FileFacts(
            url: url,
            modified: modified,
            lastUsed: nil,
            size: Int64(values.fileSize ?? 0),
            isUploaded: values.ubiquitousItemIsUploaded == true,
            hasLocalCopy: hasLocalCopy,
            isPinned: isPinned(url, roots: roots)
        )
    }
}

/// Scans only the folders the user granted. On iOS/iPadOS `touched` is the modification date
/// alone (the owner accepted this platform deviation; Files exposes no last-opened date).
nonisolated struct MobileFolderScanner: CloudScanning {
    let roots: [URL]

    func scan(
        retentionDays: Int,
        now: Date,
        progress: @escaping @Sendable (Int) -> Void
    ) throws -> ScanResult {
        var facts: [FileFacts] = []
        var checked = 0

        for root in roots {
            guard
                let enumerator = FileManager.default.enumerator(
                    at: root,
                    includingPropertiesForKeys: Array(MobileFileProbe.keys),
                    options: [.skipsHiddenFiles],
                    errorHandler: { _, _ in true }
                )
            else { continue }

            while let url = enumerator.nextObject() as? URL {
                if Task.isCancelled { throw CancellationError() }
                guard
                    let values = try? url.resourceValues(forKeys: MobileFileProbe.keys),
                    let factsForURL = MobileFileProbe.facts(
                        for: url,
                        values: values,
                        roots: roots
                    )
                else { continue }

                if values.isDirectory == true {
                    enumerator.skipDescendants()
                }
                facts.append(factsForURL)
                checked += 1
                if checked % 250 == 0 { progress(checked) }
            }
        }

        let plan = SelectionPolicy.plan(
            facts: facts,
            now: now,
            retentionDays: retentionDays
        )
        progress(checked)
        return ScanResult(
            candidates: plan.candidates,
            skipped: plan.skipped,
            filesConsidered: checked
        )
    }
}

/// Revalidates a candidate immediately before eviction; refuses anything outside a granted
/// folder and symlinks. (See ADR 0004 and the Mac validator's rationale.)
nonisolated struct MobileCandidateValidator: EvictionValidating {
    let roots: [URL]

    func isStillEligible(
        _ candidate: Candidate,
        retentionDays: Int,
        now: Date
    ) -> Bool {
        guard MobileFileProbe.isWithinRoot(candidate.url, roots: roots) else { return false }
        guard
            let values = try? candidate.url.resourceValues(forKeys: MobileFileProbe.keys),
            let facts = MobileFileProbe.facts(
                for: candidate.url,
                values: values,
                roots: roots
            )
        else { return false }
        return SelectionPolicy.ineligibility(
            for: facts,
            now: now,
            retentionDays: retentionDays
        ) == nil
    }
}
