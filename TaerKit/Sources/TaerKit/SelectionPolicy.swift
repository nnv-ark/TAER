import Foundation

/// Everything TAER needs to know about one file in order to decide whether it is eligible.
public struct FileFacts: Sendable, Equatable {
    public let url: URL
    public let modified: Date
    public let lastUsed: Date?
    public let size: Int64
    public let isUploaded: Bool
    public let hasLocalCopy: Bool
    public let isPinned: Bool

    public init(
        url: URL,
        modified: Date,
        lastUsed: Date?,
        size: Int64,
        isUploaded: Bool,
        hasLocalCopy: Bool,
        isPinned: Bool
    ) {
        self.url = url
        self.modified = modified
        self.lastUsed = lastUsed
        self.size = size
        self.isUploaded = isUploaded
        self.hasLocalCopy = hasLocalCopy
        self.isPinned = isPinned
    }
}

public enum IneligibleReason: String, Codable, Sendable, Equatable {
    case modifiedRecently
    case openedRecently
    case pinned
    case notUploaded
    case alreadyInCloud
}

/// Counts of files that were considered but skipped, by reason.
public struct SkipCounts: Codable, Sendable, Equatable {
    public var modifiedRecently: Int
    public var openedRecently: Int
    public var pinned: Int
    public var notUploaded: Int
    public var alreadyInCloud: Int
    /// Candidates that passed the scan but no longer qualified at eviction time.
    public var changedSinceScan: Int

    public init(
        modifiedRecently: Int = 0,
        openedRecently: Int = 0,
        pinned: Int = 0,
        notUploaded: Int = 0,
        alreadyInCloud: Int = 0,
        changedSinceScan: Int = 0
    ) {
        self.modifiedRecently = modifiedRecently
        self.openedRecently = openedRecently
        self.pinned = pinned
        self.notUploaded = notUploaded
        self.alreadyInCloud = alreadyInCloud
        self.changedSinceScan = changedSinceScan
    }

    public var total: Int {
        modifiedRecently + openedRecently + pinned + notUploaded + alreadyInCloud + changedSinceScan
    }

    mutating func record(_ reason: IneligibleReason) {
        switch reason {
        case .modifiedRecently: modifiedRecently += 1
        case .openedRecently: openedRecently += 1
        case .pinned: pinned += 1
        case .notUploaded: notUploaded += 1
        case .alreadyInCloud: alreadyInCloud += 1
        }
    }
}

/// A file that TAER will evict, in the order it will be handled.
public struct Candidate: Sendable, Equatable, Identifiable {
    public let url: URL
    public let touched: Date
    public let size: Int64

    public var id: URL { url }

    public init(url: URL, touched: Date, size: Int64) {
        self.url = url
        self.touched = touched
        self.size = size
    }
}

/// The pure rules: is a file eligible, and in what order are candidates processed?
public enum SelectionPolicy {
    /// The instant before which a file's touched date must fall to be untouched for the window.
    public static func cutoff(now: Date, retentionDays: Int) -> Date {
        now.addingTimeInterval(-Double(max(0, retentionDays)) * 86_400)
    }

    public static func touched(modified: Date, lastUsed: Date?) -> Date {
        max(modified, lastUsed ?? modified)
    }

    public static func ineligibility(
        for facts: FileFacts,
        now: Date,
        retentionDays: Int
    ) -> IneligibleReason? {
        let cutoff = cutoff(now: now, retentionDays: retentionDays)
        if facts.modified >= cutoff { return .modifiedRecently }
        if let lastUsed = facts.lastUsed, lastUsed >= cutoff { return .openedRecently }
        if facts.isPinned { return .pinned }
        if !facts.isUploaded { return .notUploaded }
        if !facts.hasLocalCopy { return .alreadyInCloud }
        return nil
    }

    public static func plan(
        facts: [FileFacts],
        now: Date,
        retentionDays: Int
    ) -> (candidates: [Candidate], skipped: SkipCounts) {
        var skipped = SkipCounts()
        var candidates: [Candidate] = []
        candidates.reserveCapacity(facts.count)

        for fact in facts {
            if let reason = ineligibility(for: fact, now: now, retentionDays: retentionDays) {
                skipped.record(reason)
                continue
            }
            candidates.append(
                Candidate(
                    url: fact.url,
                    touched: touched(modified: fact.modified, lastUsed: fact.lastUsed),
                    size: fact.size
                )
            )
        }

        return (oldestFirst(candidates), skipped)
    }

    public static func oldestFirst(_ candidates: [Candidate]) -> [Candidate] {
        candidates.sorted { lhs, rhs in
            if lhs.touched == rhs.touched {
                return lhs.url.path < rhs.url.path
            }
            return lhs.touched < rhs.touched
        }
    }
}
