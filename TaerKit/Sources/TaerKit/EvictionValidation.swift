import Foundation

/// Re-checks one candidate immediately before it is evicted. Scan facts can be minutes or
/// hours old by then; the file may have been edited, opened or pinned in the meantime.
public protocol EvictionValidating: Sendable {
    func isStillEligible(_ candidate: Candidate, retentionDays: Int, now: Date) -> Bool
}

/// The production validator: reads the file's current facts and re-applies the selection
/// rules, and refuses anything outside the iCloud Drive root or reached through a symlink.
#if os(macOS)
    public struct CloudCandidateValidator: EvictionValidating {
        public let root: URL

        public init(root: URL = CloudScanner.defaultRoot) {
            self.root = root
        }

        public func isStillEligible(
            _ candidate: Candidate,
            retentionDays: Int,
            now: Date
        ) -> Bool {
            guard CloudScanner.isWithinRoot(candidate.url, root: root) else { return false }
            guard
                let values = try? candidate.url.resourceValues(forKeys: CloudScanner.resourceKeys)
            else { return false }
            guard
                let facts = CloudScanner.facts(
                    for: candidate.url,
                    values: values,
                    root: root,
                    size: candidate.size
                )
            else { return false }
            return SelectionPolicy.ineligibility(
                for: facts,
                now: now,
                retentionDays: retentionDays
            ) == nil
        }
    }
#endif
