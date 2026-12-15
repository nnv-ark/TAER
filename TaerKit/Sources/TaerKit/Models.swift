import Foundation

/// The result of one run. Persisted as the last manual or scheduled run.
public struct RunSummary: Codable, Sendable, Equatable {
    public let startedAt: Date
    public let finishedAt: Date
    public let dryRun: Bool
    public let retentionDays: Int
    public let candidates: Int
    public let evicted: Int
    public let failed: Int
    public let freedBytes: Int64
    public let skipped: SkipCounts
    public let backendName: String
    public let failureSamples: [String]

    public var duration: TimeInterval { finishedAt.timeIntervalSince(startedAt) }

    public init(
        startedAt: Date,
        finishedAt: Date,
        dryRun: Bool,
        retentionDays: Int,
        candidates: Int,
        evicted: Int,
        failed: Int,
        freedBytes: Int64,
        skipped: SkipCounts,
        backendName: String,
        failureSamples: [String]
    ) {
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.dryRun = dryRun
        self.retentionDays = retentionDays
        self.candidates = candidates
        self.evicted = evicted
        self.failed = failed
        self.freedBytes = freedBytes
        self.skipped = skipped
        self.backendName = backendName
        self.failureSamples = failureSamples
    }
}

/// The output of a scan: the oldest-first plan and the skip counts behind it.
public struct ScanResult: Sendable, Equatable {
    public let candidates: [Candidate]
    public let skipped: SkipCounts
    public let filesConsidered: Int

    public init(candidates: [Candidate], skipped: SkipCounts, filesConsidered: Int) {
        self.candidates = candidates
        self.skipped = skipped
        self.filesConsidered = filesConsidered
    }
}

public enum ScanError: Error, LocalizedError, Sendable, Equatable {
    case permissionDenied(path: String)
    case missingRoot(path: String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied(let path):
            "TAER cannot read \(path). Click Allow on the macOS iCloud Drive prompt, or enable iCloud Drive for TAER in System Settings → Privacy & Security → Files & Folders, then try again."
        case .missingRoot(let path):
            "The iCloud Drive folder does not exist at \(path)."
        }
    }
}

/// Progress events from a run, in order.
public enum RunEvent: Sendable, Equatable {
    case scanning(filesChecked: Int)
    case scanned(candidateCount: Int, skipped: SkipCounts)
    case progress(processed: Int, evicted: Int, failed: Int, total: Int, touched: Date)
    case finished(RunSummary)
}
