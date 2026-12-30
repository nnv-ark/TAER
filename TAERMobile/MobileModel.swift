import Foundation
import Observation
import TaerKit
import UIKit
import os

@MainActor
@Observable
final class MobileModel {
    enum RunKind: Equatable {
        case manual
        case preview
        case background
    }

    enum Activity: Equatable {
        case scanning(filesChecked: Int)
        case evicting(
            processed: Int,
            evicted: Int,
            failed: Int,
            total: Int,
            touched: Date?
        )
    }

    private enum Keys {
        static let retentionDays = "retentionDays"
        static let dailyHour = "dailyHour"
        static let lastSummary = "lastSummary"
    }

    static let shared = MobileModel()

    let store: FolderStore
    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "is.nnv.taer", category: "mobile")

    private(set) var activeFolders: [ResolvedFolder] = []
    var folderErrors: [String] = []
    private(set) var retentionDays: Int
    private(set) var dailyHour: Int
    private(set) var lastSummary: RunSummary?
    private(set) var previewSummary: RunSummary?
    private(set) var lastError: String?
    private(set) var nextBackgroundDate: Date?
    private(set) var activity: Activity?

    private var runTask: Task<Void, Never>?
    private var started = false

    init(store: FolderStore = FolderStore(), defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        let storedDays = defaults.integer(forKey: Keys.retentionDays)
        self.retentionDays = storedDays == 0 ? 30 : min(max(storedDays, 1), 365)
        let storedHour = defaults.object(forKey: Keys.dailyHour) as? Int ?? 3
        self.dailyHour = min(max(storedHour, 0), 23)
        if let data = defaults.data(forKey: Keys.lastSummary),
            let summary = try? JSONDecoder().decode(RunSummary.self, from: data)
        {
            self.lastSummary = summary
        }

        #if DEBUG
            if ProcessInfo.processInfo.environment["TAER_SNAPSHOT"] == "1" {
                store.setSnapshotGrants(["Documents", "Projects", "Archive"])
                let now = Date()
                let skipped = SkipCounts(
                    modifiedRecently: 63,
                    openedRecently: 12,
                    pinned: 4,
                    notUploaded: 0,
                    alreadyInCloud: 1841,
                    changedSinceScan: 1
                )
                self.retentionDays = 30
                self.lastSummary = RunSummary(
                    startedAt: now.addingTimeInterval(-3_720),
                    finishedAt: now.addingTimeInterval(-3_600),
                    dryRun: false,
                    retentionDays: 30,
                    candidates: 128,
                    evicted: 126,
                    failed: 2,
                    freedBytes: 4_600_000_000,
                    skipped: skipped,
                    backendName: "FileManager",
                    failureSamples: []
                )
                self.previewSummary = RunSummary(
                    startedAt: now.addingTimeInterval(-600),
                    finishedAt: now.addingTimeInterval(-590),
                    dryRun: true,
                    retentionDays: 30,
                    candidates: 96,
                    evicted: 96,
                    failed: 0,
                    freedBytes: 3_400_000_000,
                    skipped: skipped,
                    backendName: "preview",
                    failureSamples: []
                )
            }
        #endif
    }

    func start() {
        guard !started else { return }
        started = true
        #if DEBUG
            if ProcessInfo.processInfo.environment["TAER_SNAPSHOT"] == "1" {
                nextBackgroundDate = DailySchedule(hour: dailyHour).nextOccurrence(after: Date())
                return
            }
        #endif
        refreshAccess()
        scheduleBackground()
    }

    var isRunning: Bool { activity != nil }

    func refreshAccess() {
        for folder in activeFolders where folder.startedSecurityScope {
            folder.url.stopAccessingSecurityScopedResource()
        }
        let resolved = store.resolveAll()
        activeFolders = resolved.folders
        folderErrors = resolved.failures
    }

    func addFolders(_ urls: [URL]) {
        guard activity == nil else { return }
        do {
            try store.add(urls)
            refreshAccess()
            lastError = nil
        } catch {
            folderErrors = [error.localizedDescription]
        }
    }

    func removeFolder(_ id: UUID) {
        guard activity == nil else { return }
        store.remove(id)
        refreshAccess()
        lastError = nil
    }

    func setRetentionDays(_ days: Int) {
        let clamped = min(max(days, 1), 365)
        guard clamped != retentionDays else { return }
        retentionDays = clamped
        defaults.set(clamped, forKey: Keys.retentionDays)
    }

    func setDailyHour(_ hour: Int) {
        let clamped = min(max(hour, 0), 23)
        guard clamped != dailyHour else { return }
        dailyHour = clamped
        defaults.set(clamped, forKey: Keys.dailyHour)
        scheduleBackground()
    }

    func scheduleBackground() {
        let next = DailySchedule(hour: dailyHour).nextOccurrence(after: Date())
        nextBackgroundDate = next
        BackgroundScheduler.schedule(at: next)
    }

    func run(kind: RunKind) {
        guard activity == nil else { return }
        runTask = Task { [weak self] in
            await self?.performRun(kind: kind)
        }
    }

    func cancelRun() {
        runTask?.cancel()
    }

    /// Called by the BGProcessingTask handler. Returns whether the scan completed successfully.
    func runInBackground() async -> Bool {
        guard activity == nil else { return false }
        refreshAccess()
        guard !activeFolders.isEmpty else { return false }
        return await performRun(kind: .background)
    }

    @discardableResult
    private func performRun(kind: RunKind) async -> Bool {
        guard activity == nil else { return false }
        guard !activeFolders.isEmpty else {
            lastError = "Choose at least one iCloud Drive folder first."
            return false
        }

        let dryRun = kind == .preview
        let days = retentionDays
        let roots = activeFolders.map(\.url)
        lastError = nil
        activity = .scanning(filesChecked: 0)
        updateIdleTimer()
        logger.info(
            "run start kind=\(String(describing: kind), privacy: .public) dryRun=\(dryRun, privacy: .public) retentionDays=\(days, privacy: .public)"
        )

        let runner = EvictionRunner(
            scanner: MobileFolderScanner(roots: roots),
            backend: FileManagerEvictionBackend(),
            validator: MobileCandidateValidator(roots: roots)
        )

        do {
            for try await event in runner.run(retentionDays: days, dryRun: dryRun) {
                switch event {
                case .scanning(let filesChecked):
                    activity = .scanning(filesChecked: filesChecked)
                case .scanned(let candidateCount, _):
                    if !dryRun {
                        activity = .evicting(
                            processed: 0,
                            evicted: 0,
                            failed: 0,
                            total: candidateCount,
                            touched: nil
                        )
                    }
                case .progress(let processed, let evicted, let failed, let total, let touched):
                    activity = .evicting(
                        processed: processed,
                        evicted: evicted,
                        failed: failed,
                        total: total,
                        touched: touched
                    )
                case .finished(let summary):
                    if dryRun {
                        previewSummary = summary
                    } else {
                        lastSummary = summary
                        persist(summary)
                    }
                    log(summary, kind: kind)
                }
            }
            if Task.isCancelled { throw CancellationError() }
            activity = nil
            updateIdleTimer()
            scheduleBackground()
            return true
        } catch {
            activity = nil
            updateIdleTimer()
            if !(error is CancellationError) {
                lastError = error.localizedDescription
                logger.error("run failed: \(error.localizedDescription, privacy: .private)")
            }
            scheduleBackground()
            return false
        }
    }

    private func persist(_ summary: RunSummary) {
        if let data = try? JSONEncoder().encode(summary) {
            defaults.set(data, forKey: Keys.lastSummary)
        }
    }

    private func log(_ summary: RunSummary, kind: RunKind) {
        let label: String =
            switch kind {
            case .manual: "manual"
            case .preview: "preview"
            case .background: "background"
            }
        let freedMB = String(format: "%.1f", Double(summary.freedBytes) / 1_048_576)
        let line =
            "\(label) dryRun=\(summary.dryRun) candidates=\(summary.candidates) "
            + "evicted=\(summary.evicted) failed=\(summary.failed) freedMB=\(freedMB) "
            + "backend=\(summary.backendName) "
            + "skipped(modified=\(summary.skipped.modifiedRecently) "
            + "opened=\(summary.skipped.openedRecently) pinned=\(summary.skipped.pinned) "
            + "notUploaded=\(summary.skipped.notUploaded) cloudOnly=\(summary.skipped.alreadyInCloud) "
            + "changedDuringRun=\(summary.skipped.changedSinceScan))"
        logger.info("\(line, privacy: .public)")
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = activity != nil
    }
}
