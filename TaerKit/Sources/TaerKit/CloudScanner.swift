import Foundation

#if os(macOS)
    import CoreServices
    import Darwin
#endif

/// The seam the eviction flow uses to obtain a plan. Production uses `CloudScanner`; tests
/// inject a fake.
public protocol CloudScanning: Sendable {
    func scan(
        retentionDays: Int,
        now: Date,
        progress: @escaping @Sendable (Int) -> Void
    ) throws -> ScanResult
}

/// Scans the iCloud Drive root and produces the oldest-first candidate plan.
#if os(macOS)
    public struct CloudScanner: CloudScanning {
        public static let defaultRoot = URL(
            fileURLWithPath: NSHomeDirectory()
        ).appending(
            path: "Library/Mobile Documents/com~apple~CloudDocs",
            directoryHint: .isDirectory
        )

        static let pinnedAttribute = "com.apple.fileprovider.pinned"

        static let resourceKeys: Set<URLResourceKey> = [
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

        static let packageExtensions: Set<String> = [
            "app", "framework", "bundle", "pages", "numbers", "key", "rtfd",
            "photoslibrary", "logicx", "band", "xcodeproj", "imovielibrary",
            "fcpbundle", "aep", "sparsebundle", "workflow", "scriv", "sketch",
        ]

        /// The directory whose contents are scanned; injectable for tests and future providers.
        public let root: URL

        public init(root: URL = CloudScanner.defaultRoot) {
            self.root = root
        }

        /// True when TAER can list the iCloud Drive root. Used for readiness (iCloud Drive access).
        public static func canReadRoot(_ root: URL = CloudScanner.defaultRoot) -> Bool {
            (try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) != nil
        }

        public func scan(
            retentionDays: Int,
            now: Date,
            progress: @escaping @Sendable (Int) -> Void
        ) throws -> ScanResult {
            let fileManager = FileManager.default
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory),
                isDirectory.boolValue
            else {
                throw ScanError.missingRoot(path: root.path)
            }
            do {
                _ = try fileManager.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )
            } catch {
                throw ScanError.permissionDenied(path: root.path)
            }

            guard
                let enumerator = fileManager.enumerator(
                    at: root,
                    includingPropertiesForKeys: Array(Self.resourceKeys),
                    options: [.skipsHiddenFiles],
                    errorHandler: { _, _ in true }
                )
            else {
                throw ScanError.permissionDenied(path: root.path)
            }

            var facts: [FileFacts] = []
            facts.reserveCapacity(16_000)
            var checked = 0

            while let url = enumerator.nextObject() as? URL {
                if Task.isCancelled {
                    throw CancellationError()
                }

                let values: URLResourceValues
                do {
                    values = try url.resourceValues(forKeys: Self.resourceKeys)
                } catch {
                    continue
                }
                guard values.isSymbolicLink != true else { continue }

                let isDirectory = values.isDirectory == true
                let isPackage = isDirectory && Self.isPackage(url, values: values)
                if isDirectory {
                    if isPackage {
                        enumerator.skipDescendants()
                    } else {
                        continue
                    }
                }
                guard values.isRegularFile == true || isPackage else { continue }

                let size = isPackage ? Self.totalSize(of: url) : Int64(values.fileSize ?? 0)
                guard let factsForURL = Self.facts(for: url, values: values, root: root, size: size) else {
                    continue
                }

                checked += 1
                if checked % 250 == 0 {
                    progress(checked)
                }
                facts.append(factsForURL)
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

        static func isPackage(_ url: URL, values: URLResourceValues) -> Bool {
            values.isPackage == true || packageExtensions.contains(url.pathExtension.lowercased())
        }

        /// Builds the facts for one iCloud Drive item. Returns nil for anything TAER will not
        /// consider: symlinks, non-package folders, non-iCloud items, or items without a
        /// modification date. Shared by the scanner and the just-before-eviction validator.
        static func facts(
            for url: URL,
            values: URLResourceValues,
            root: URL,
            size: Int64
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
                lastUsed: lastUsedDate(url),
                size: size,
                isUploaded: values.ubiquitousItemIsUploaded == true,
                hasLocalCopy: hasLocalCopy,
                isPinned: isPinned(url, root: root)
            )
        }

        static func lastUsedDate(_ url: URL) -> Date? {
            guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else {
                return nil
            }
            return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        }

        /// True when the file, or any ancestor up to and including the scan root, carries the
        /// "Keep Downloaded" pin xattr.
        static func isPinned(_ url: URL, root: URL) -> Bool {
            let attribute = pinnedAttribute
            let rootPath = root.path
            var current = url
            while current.path == rootPath || current.path.hasPrefix(rootPath + "/") {
                if getxattr(current.path, attribute, nil, 0, 0, 0) > 0 {
                    return true
                }
                if current.path == rootPath { break }
                let parent = current.deletingLastPathComponent()
                if parent.path == current.path { break }
                current = parent
            }
            return false
        }

        static func isWithinRoot(_ url: URL, root: URL) -> Bool {
            let rootPath = root.standardizedFileURL.path
            let path = url.standardizedFileURL.path
            let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            return path == rootPath || path.hasPrefix(prefix)
        }

        private static func totalSize(of url: URL) -> Int64 {
            guard
                let enumerator = FileManager.default.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                    errorHandler: { _, _ in true }
                )
            else { return 0 }

            var total: Int64 = 0
            while let child = enumerator.nextObject() as? URL {
                guard
                    let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                    values.isRegularFile == true
                else { continue }
                total += Int64(values.fileSize ?? 0)
            }
            return total
        }
    }
#endif
