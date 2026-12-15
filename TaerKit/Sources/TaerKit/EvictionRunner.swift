import Foundation

/// A run: scan off the main actor, sort candidates oldest first, revalidate and evict them in
/// bounded parallel batches, and report progress as `RunEvent`s.
public struct EvictionRunner: Sendable {
    public static let defaultConcurrency = 8
    public static let maximumFailureSamples = 20

    private let scanner: any CloudScanning
    private let backend: any EvictionBackend
    private let validator: any EvictionValidating
    private let concurrency: Int

    public init(
        scanner: any CloudScanning = CloudScanner(),
        backend: any EvictionBackend = EvictionBackendResolver.defaultBackend(),
        validator: any EvictionValidating = CloudCandidateValidator(),
        concurrency: Int = EvictionRunner.defaultConcurrency
    ) {
        self.scanner = scanner
        self.backend = backend
        self.validator = validator
        self.concurrency = max(1, concurrency)
    }

    public func run(
        retentionDays: Int,
        now: Date = Date(),
        dryRun: Bool
    ) -> AsyncThrowingStream<RunEvent, Error> {
        let scanner = self.scanner
        let backend = self.backend
        let validator = self.validator
        let concurrency = self.concurrency
        return AsyncThrowingStream { continuation in
            let scanTask = ScanTaskBox()
            let task = Task {
                let startedAt = Date()
                do {
                    let detached = Task.detached(priority: .userInitiated) {
                        try scanner.scan(retentionDays: retentionDays, now: now) { checked in
                            continuation.yield(.scanning(filesChecked: checked))
                        }
                    }
                    scanTask.set(detached)
                    let scanResult = try await detached.value

                    continuation.yield(
                        .scanned(
                            candidateCount: scanResult.candidates.count,
                            skipped: scanResult.skipped
                        )
                    )

                    // Defensive: the oldest-first invariant is enforced by the runner too, so
                    // any scanner implementation yields the same order.
                    let candidates = SelectionPolicy.oldestFirst(scanResult.candidates)
                    let total = candidates.count

                    if dryRun {
                        let summary = RunSummary(
                            startedAt: startedAt,
                            finishedAt: Date(),
                            dryRun: true,
                            retentionDays: retentionDays,
                            candidates: total,
                            evicted: total,
                            failed: 0,
                            freedBytes: candidates.reduce(0) { $0 + $1.size },
                            skipped: scanResult.skipped,
                            backendName: "preview",
                            failureSamples: []
                        )
                        continuation.yield(.finished(summary))
                        continuation.finish()
                        return
                    }

                    var skipped = scanResult.skipped
                    var evicted = 0
                    var failed = 0
                    var freedBytes: Int64 = 0
                    var failureSamples: [String] = []
                    var processed = 0
                    var nextIndex = 0

                    await withTaskGroup(of: EvictionOutcome.self) { group in
                        let initial = min(concurrency, total)
                        while nextIndex < initial {
                            let candidate = candidates[nextIndex]
                            nextIndex += 1
                            group.addTask {
                                await Self.process(
                                    candidate,
                                    using: backend,
                                    validator: validator,
                                    retentionDays: retentionDays
                                )
                            }
                        }

                        while let outcome = await group.next() {
                            processed += 1
                            switch outcome {
                            case .evicted(let candidate):
                                evicted += 1
                                freedBytes += candidate.size
                            case .failed(let candidate, let failure):
                                failed += 1
                                if failureSamples.count < Self.maximumFailureSamples {
                                    failureSamples.append("\(Self.displayPath(candidate.url)): \(failure)")
                                }
                            case .skipped:
                                skipped.changedSinceScan += 1
                            }

                            if processed % 10 == 0 || processed == total {
                                continuation.yield(
                                    .progress(
                                        processed: processed,
                                        evicted: evicted,
                                        failed: failed,
                                        total: total,
                                        touched: outcome.candidate.touched
                                    )
                                )
                            }

                            if nextIndex < total {
                                let candidate = candidates[nextIndex]
                                nextIndex += 1
                                group.addTask {
                                    await Self.process(
                                        candidate,
                                        using: backend,
                                        validator: validator,
                                        retentionDays: retentionDays
                                    )
                                }
                            }
                        }
                    }

                    let summary = RunSummary(
                        startedAt: startedAt,
                        finishedAt: Date(),
                        dryRun: false,
                        retentionDays: retentionDays,
                        candidates: total,
                        evicted: evicted,
                        failed: failed,
                        freedBytes: freedBytes,
                        skipped: skipped,
                        backendName: backend.name,
                        failureSamples: failureSamples
                    )
                    continuation.yield(.finished(summary))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                scanTask.cancel()
            }
        }
    }

    private static func process(
        _ candidate: Candidate,
        using backend: any EvictionBackend,
        validator: any EvictionValidating,
        retentionDays: Int
    ) async -> EvictionOutcome {
        guard validator.isStillEligible(candidate, retentionDays: retentionDays, now: Date()) else {
            return .skipped(candidate)
        }
        do {
            try await backend.evict(candidate.url)
            return .evicted(candidate)
        } catch {
            return .failed(candidate, failureDescription(error))
        }
    }

    private static func displayPath(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }

    private static func failureDescription(_ error: Error) -> String {
        let raw = error.localizedDescription
            .replacingOccurrences(of: NSHomeDirectory(), with: "~")
            .replacingOccurrences(of: "\n", with: " ")
        return raw.count > 300 ? String(raw.prefix(300)) + "…" : raw
    }
}

private enum EvictionOutcome: Sendable {
    case evicted(Candidate)
    case failed(Candidate, String)
    case skipped(Candidate)

    var candidate: Candidate {
        switch self {
        case .evicted(let candidate),
            .failed(let candidate, _),
            .skipped(let candidate):
            return candidate
        }
    }
}

/// Holds the detached scan task so stream termination can cancel a long scan.
private final class ScanTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<ScanResult, any Error>?

    func set(_ task: Task<ScanResult, any Error>) {
        lock.lock()
        self.task = task
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        task?.cancel()
        lock.unlock()
    }
}
