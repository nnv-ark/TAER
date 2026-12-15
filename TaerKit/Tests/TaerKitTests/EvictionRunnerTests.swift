import Foundation
import Testing

@testable import TaerKit

private let runnerNow = Date(timeIntervalSince1970: 1_800_000_000)

private struct FakeScanner: CloudScanning {
    let result: ScanResult

    func scan(
        retentionDays: Int,
        now: Date,
        progress: @escaping @Sendable (Int) -> Void
    ) throws -> ScanResult {
        progress(result.filesConsidered)
        return result
    }
}

private struct AllowAllValidator: EvictionValidating {
    func isStillEligible(_ candidate: Candidate, retentionDays: Int, now: Date) -> Bool {
        true
    }
}

private struct AllowingValidator: EvictionValidating {
    let allowed: Set<URL>

    func isStillEligible(_ candidate: Candidate, retentionDays: Int, now: Date) -> Bool {
        allowed.contains(candidate.url)
    }
}

private actor RecordingBackend: EvictionBackend {
    nonisolated let name = "recording"

    private let failing: Set<URL>
    private let delay: Duration
    private var evicted: [URL] = []
    private var inFlight = 0
    private var maxInFlight = 0

    init(failing: Set<URL> = [], delay: Duration = .zero) {
        self.failing = failing
        self.delay = delay
    }

    func evict(_ url: URL) async throws {
        inFlight += 1
        maxInFlight = max(maxInFlight, inFlight)
        if delay > .zero {
            try? await Task.sleep(for: delay)
        }
        inFlight -= 1
        if failing.contains(url) {
            throw TestFailure(url: url)
        }
        evicted.append(url)
    }

    func snapshot() -> (evicted: [URL], maxInFlight: Int) {
        (evicted, maxInFlight)
    }
}

private struct TestFailure: Error, Sendable {
    let url: URL
}

private func candidate(
    _ name: String,
    touchedDaysAgo: Double,
    size: Int64 = 100
) -> Candidate {
    Candidate(
        url: URL(fileURLWithPath: "/cloud/\(name)"),
        touched: runnerNow.addingTimeInterval(-touchedDaysAgo * 86_400),
        size: size
    )
}

private func scanResult(_ candidates: [Candidate]) -> ScanResult {
    ScanResult(candidates: candidates, skipped: SkipCounts(), filesConsidered: candidates.count)
}

private func collect(_ stream: AsyncThrowingStream<RunEvent, Error>) async throws -> [RunEvent] {
    var events: [RunEvent] = []
    for try await event in stream {
        events.append(event)
    }
    return events
}

private func finishedSummary(in events: [RunEvent]) -> RunSummary? {
    for event in events.reversed() {
        if case .finished(let summary) = event { return summary }
    }
    return nil
}

@Test func evictsOldestFirstWhenConcurrencyIsOne() async throws {
    let scanner = FakeScanner(
        result: scanResult([
            candidate("new", touchedDaysAgo: 10),
            candidate("old", touchedDaysAgo: 100),
            candidate("middle", touchedDaysAgo: 50),
        ])
    )
    let backend = RecordingBackend()
    let runner = EvictionRunner(
        scanner: scanner,
        backend: backend,
        validator: AllowAllValidator(),
        concurrency: 1
    )

    let events = try await collect(runner.run(retentionDays: 30, now: runnerNow, dryRun: false))
    let snapshot = await backend.snapshot()

    #expect(snapshot.evicted.map(\.lastPathComponent) == ["old", "middle", "new"])
    #expect(finishedSummary(in: events)?.evicted == 3)
    #expect(finishedSummary(in: events)?.backendName == "recording")
}

@Test func previewEvictsNothing() async throws {
    let candidates = [
        candidate("a", touchedDaysAgo: 100, size: 150),
        candidate("b", touchedDaysAgo: 50, size: 250),
    ]
    let scanner = FakeScanner(result: scanResult(candidates))
    let backend = RecordingBackend()
    let runner = EvictionRunner(
        scanner: scanner,
        backend: backend,
        validator: AllowAllValidator(),
        concurrency: 4
    )

    let events = try await collect(runner.run(retentionDays: 30, now: runnerNow, dryRun: true))
    let summary = finishedSummary(in: events)
    let snapshot = await backend.snapshot()

    #expect(snapshot.evicted.isEmpty)
    #expect(summary?.dryRun == true)
    #expect(summary?.evicted == 2)
    #expect(summary?.failed == 0)
    #expect(summary?.freedBytes == 400)
    #expect(summary?.backendName == "preview")
}

@Test func failuresAreCountedAndSampled() async throws {
    let candidates = (0..<25).map { candidate(String(format: "file-%02d", $0), touchedDaysAgo: 100) }
    let scanner = FakeScanner(result: scanResult(candidates))
    let failing = Set(candidates.map(\.url))
    let backend = RecordingBackend(failing: failing)
    let runner = EvictionRunner(
        scanner: scanner,
        backend: backend,
        validator: AllowAllValidator(),
        concurrency: 4
    )

    let events = try await collect(runner.run(retentionDays: 30, now: runnerNow, dryRun: false))
    let summary = finishedSummary(in: events)

    #expect(summary?.candidates == 25)
    #expect(summary?.evicted == 0)
    #expect(summary?.failed == 25)
    #expect(summary?.failureSamples.count == 20)
}

@Test func failureDoesNotStopRemainingFiles() async throws {
    let candidates = [
        candidate("a", touchedDaysAgo: 100),
        candidate("b", touchedDaysAgo: 90),
        candidate("c", touchedDaysAgo: 80),
    ]
    let scanner = FakeScanner(result: scanResult(candidates))
    let backend = RecordingBackend(failing: [candidates[1].url])
    let runner = EvictionRunner(
        scanner: scanner,
        backend: backend,
        validator: AllowAllValidator(),
        concurrency: 1
    )

    let events = try await collect(runner.run(retentionDays: 30, now: runnerNow, dryRun: false))
    let summary = finishedSummary(in: events)

    #expect(summary?.evicted == 2)
    #expect(summary?.failed == 1)
    #expect(summary?.failureSamples.count == 1)
    #expect(summary?.failureSamples.first?.contains("b") == true)
}

@Test func candidatesThatChangedAfterScanAreSkipped() async throws {
    let allowedFirst = candidate("a", touchedDaysAgo: 100)
    let changed = candidate("b", touchedDaysAgo: 90)
    let allowedLast = candidate("c", touchedDaysAgo: 80)
    let scanner = FakeScanner(result: scanResult([allowedFirst, changed, allowedLast]))
    let backend = RecordingBackend()
    let validator = AllowingValidator(allowed: [allowedFirst.url, allowedLast.url])
    let runner = EvictionRunner(
        scanner: scanner,
        backend: backend,
        validator: validator,
        concurrency: 1
    )

    let events = try await collect(runner.run(retentionDays: 30, now: runnerNow, dryRun: false))
    let summary = finishedSummary(in: events)
    let snapshot = await backend.snapshot()

    #expect(snapshot.evicted.map(\.lastPathComponent) == ["a", "c"])
    #expect(summary?.candidates == 3)
    #expect(summary?.evicted == 2)
    #expect(summary?.failed == 0)
    #expect(summary?.skipped.changedSinceScan == 1)
}

@Test func concurrencyIsBounded() async throws {
    let candidates = (0..<20).map { candidate("file-\($0)", touchedDaysAgo: Double(100 + $0)) }
    let scanner = FakeScanner(result: scanResult(candidates))
    let backend = RecordingBackend(delay: .milliseconds(50))
    let runner = EvictionRunner(
        scanner: scanner,
        backend: backend,
        validator: AllowAllValidator(),
        concurrency: 8
    )

    let events = try await collect(runner.run(retentionDays: 30, now: runnerNow, dryRun: false))
    let snapshot = await backend.snapshot()

    #expect(snapshot.evicted.count == 20)
    #expect(snapshot.maxInFlight <= 8)
    #expect(snapshot.maxInFlight > 1)
    #expect(finishedSummary(in: events)?.evicted == 20)
}

@Test func runEventsStartWithScanningAndEndWithFinished() async throws {
    let scanner = FakeScanner(result: scanResult([candidate("a", touchedDaysAgo: 100)]))
    let backend = RecordingBackend()
    let runner = EvictionRunner(
        scanner: scanner,
        backend: backend,
        validator: AllowAllValidator(),
        concurrency: 1
    )

    let events = try await collect(runner.run(retentionDays: 30, now: runnerNow, dryRun: false))
    #expect(events.count == 4)

    if case .scanning(let filesChecked) = events[0] {
        #expect(filesChecked == 1)
    } else {
        Issue.record("expected scanning first, got \(String(describing: events.first))")
    }

    if case .scanned(let candidateCount, let skipped) = events[1] {
        #expect(candidateCount == 1)
        #expect(skipped == SkipCounts())
    } else {
        Issue.record("expected scanned second")
    }

    if case .progress(
        let processed,
        let evicted,
        let failed,
        let total,
        _
    ) = events[2] {
        #expect(processed == 1)
        #expect(evicted == 1)
        #expect(failed == 0)
        #expect(total == 1)
    } else {
        Issue.record("expected progress third")
    }

    if case .finished = events[3] {
    } else {
        Issue.record("expected finished last")
    }
}
