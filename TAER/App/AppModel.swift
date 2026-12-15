import AppKit
import Foundation
import Observation
import ServiceManagement
import TaerKit
import os

@MainActor
@Observable
final class AppModel {
    enum RunKind: Equatable {
        case scheduled
        case manual
        case preview
    }

    enum Activity: Equatable {
        case scanning(kind: RunKind, filesChecked: Int)
        case evicting(
            kind: RunKind,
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
        static let lastRunAt = "lastRunAt"
        static let lastAttemptAt = "lastAttemptAt"
        static let setupShown = "setupShown"
    }

    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "is.nnv.taer", category: "run")

    private(set) var retentionDays: Int
    private(set) var dailyHour: Int
    private(set) var lastSummary: RunSummary?
    private(set) var lastRunAt: Date?
    private(set) var previewSummary: RunSummary?
    private(set) var lastError: String?
    private(set) var hasICloudDriveAccess: Bool
    private(set) var loginItemStatus: SMAppService.Status
    private(set) var loginItemError: String?
    private(set) var nextRunDate: Date?
    var activity: Activity?
    private(set) var shouldShowSetupOnLaunch: Bool

    private var lastAttemptAt: Date?
    private var schedulerTask: Task<Void, Never>?
    private var started = false

    init(defaults: UserDefaults = .standard) {
        let storedDays = defaults.integer(forKey: Keys.retentionDays)
        let days = storedDays == 0 ? 30 : min(max(storedDays, 1), 365)
        let storedHour = defaults.object(forKey: Keys.dailyHour) as? Int ?? 3
        let hour = min(max(storedHour, 0), 23)
        let storedSummary: RunSummary? = {
            guard let data = defaults.data(forKey: Keys.lastSummary) else { return nil }
            return try? JSONDecoder().decode(RunSummary.self, from: data)
        }()
        let lastRun = (defaults.object(forKey: Keys.lastRunAt) as? Date) ?? storedSummary?.finishedAt
        let storedAttempt = defaults.object(forKey: Keys.lastAttemptAt) as? Date
        let access = CloudScanner.canReadRoot()
        let loginStatus = LoginItem.status
        let showSetup = !defaults.bool(forKey: Keys.setupShown)
        let nextRun = DailySchedule(hour: hour).nextOccurrence(after: Date())

        self.defaults = defaults
        self.retentionDays = days
        self.dailyHour = hour
        self.lastSummary = storedSummary
        self.lastRunAt = lastRun
        self.hasICloudDriveAccess = access
        self.loginItemStatus = loginStatus
        self.shouldShowSetupOnLaunch = showSetup
        self.nextRunDate = nextRun
        self.lastAttemptAt = storedAttempt
    }

    // MARK: Lifecycle and scheduling

    func start() {
        guard !started else { return }
        started = true
        updateNextRun()
        schedulerTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    func markSetupShown() {
        shouldShowSetupOnLaunch = false
        defaults.set(true, forKey: Keys.setupShown)
    }

    private func tick() {
        updateNextRun()
        refreshLoginItemStatus()
        if !hasICloudDriveAccess {
            checkAccess()
        }
        guard activity == nil else { return }
        if let lastAttemptAt, Date().timeIntervalSince(lastAttemptAt) < 600 { return }
        guard hasICloudDriveAccess else { return }

        let schedule = DailySchedule(hour: dailyHour)
        if schedule.isRunDue(lastRunAt: lastRunAt, now: Date()) {
            run(kind: .scheduled)
        }
    }

    private func updateNextRun() {
        nextRunDate = DailySchedule(hour: dailyHour).nextOccurrence(after: Date())
    }

    // MARK: Settings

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
        updateNextRun()
    }

    var nextRunDescription: String {
        guard let nextRunDate else { return "—" }
        return nextRunDate.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    var versionString: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }

    // MARK: Permissions and login item

    func checkAccess() {
        let access = CloudScanner.canReadRoot()
        let hadAccess = hasICloudDriveAccess
        hasICloudDriveAccess = access
        if access && !hadAccess {
            setLastAttemptAt(nil)
            lastError = nil
            AppLog.append("iCloud Drive access granted")
        }
    }

    func refreshLoginItemStatus() {
        loginItemStatus = LoginItem.status
    }

    func setLoginItemEnabled(_ enabled: Bool) {
        loginItemError = nil
        do {
            try LoginItem.setEnabled(enabled)
        } catch {
            loginItemError = error.localizedDescription
            AppLog.append("login item \(enabled ? "enable" : "disable") failed: \(error.localizedDescription)")
        }
        refreshLoginItemStatus()
        if enabled && loginItemStatus == .requiresApproval {
            openLoginItemsSettings()
        }
    }

    func openLoginItemsSettings() {
        LoginItem.openSettings()
    }

    func openFilesAndFoldersSettings() {
        guard
            let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
            )
        else { return }
        NSWorkspace.shared.open(url)
    }

    func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    func openLog() {
        AppLog.ensureExists()
        NSWorkspace.shared.activateFileViewerSelecting([AppLog.url])
    }

    private func setLastAttemptAt(_ date: Date?) {
        lastAttemptAt = date
        if let date {
            defaults.set(date, forKey: Keys.lastAttemptAt)
        } else {
            defaults.removeObject(forKey: Keys.lastAttemptAt)
        }
    }

    // MARK: Running

    func run(kind: RunKind) {
        guard activity == nil else { return }
        let dryRun = kind == .preview
        if !dryRun {
            setLastAttemptAt(Date())
        }
        lastError = nil
        let days = retentionDays
        let runner = EvictionRunner(
            scanner: CloudScanner(),
            backend: EvictionBackendResolver.defaultBackend(),
            validator: CloudCandidateValidator()
        )
        activity = .scanning(kind: kind, filesChecked: 0)
        AppLog.append(
            "run start kind=\(kindLabel(kind)) dryRun=\(dryRun) retentionDays=\(days)"
        )

        Task { [weak self] in
            guard let self else { return }
            do {
                for try await event in runner.run(retentionDays: days, dryRun: dryRun) {
                    switch event {
                    case .scanning(let filesChecked):
                        self.activity = .scanning(kind: kind, filesChecked: filesChecked)
                    case .scanned(let candidateCount, _):
                        if !dryRun {
                            self.activity = .evicting(
                                kind: kind,
                                processed: 0,
                                evicted: 0,
                                failed: 0,
                                total: candidateCount,
                                touched: nil
                            )
                        }
                    case .progress(let processed, let evicted, let failed, let total, let touched):
                        self.activity = .evicting(
                            kind: kind,
                            processed: processed,
                            evicted: evicted,
                            failed: failed,
                            total: total,
                            touched: touched
                        )
                    case .finished(let summary):
                        self.activity = nil
                        if dryRun {
                            self.previewSummary = summary
                        } else {
                            self.lastSummary = summary
                            self.lastRunAt = summary.finishedAt
                            self.persist(summary)
                            self.setLastAttemptAt(nil)
                        }
                        self.log(summary, kind: kind)
                        self.updateNextRun()
                    }
                }
                self.activity = nil
            } catch {
                self.activity = nil
                self.handle(error, kind: kind)
            }
        }
    }

    private func handle(_ error: Error, kind: RunKind) {
        let message = error.localizedDescription
        lastError = message
        if let scanError = error as? ScanError, case .permissionDenied = scanError {
            hasICloudDriveAccess = false
        }
        if kind != .preview {
            setLastAttemptAt(Date())
        }
        let displayMessage = message.replacingOccurrences(
            of: NSHomeDirectory(),
            with: "~"
        )
        AppLog.append("run failed: \(displayMessage)")
        logger.error("run failed: \(displayMessage, privacy: .private)")
        updateNextRun()
    }

    private func persist(_ summary: RunSummary) {
        if let data = try? JSONEncoder().encode(summary) {
            defaults.set(data, forKey: Keys.lastSummary)
        }
        defaults.set(summary.finishedAt, forKey: Keys.lastRunAt)
    }

    private func log(_ summary: RunSummary, kind: RunKind) {
        let label = kindLabel(kind)

        let freedMB = String(format: "%.1f", Double(summary.freedBytes) / 1_048_576)
        let line =
            "\(label) dryRun=\(summary.dryRun) candidates=\(summary.candidates) "
            + "evicted=\(summary.evicted) failed=\(summary.failed) freedMB=\(freedMB) "
            + "backend=\(summary.backendName) "
            + "skipped(modified=\(summary.skipped.modifiedRecently) "
            + "opened=\(summary.skipped.openedRecently) pinned=\(summary.skipped.pinned) "
            + "notUploaded=\(summary.skipped.notUploaded) cloudOnly=\(summary.skipped.alreadyInCloud) "
            + "changedDuringRun=\(summary.skipped.changedSinceScan))"
        AppLog.append(line)
        logger.info("\(line, privacy: .public)")
        for sample in summary.failureSamples {
            AppLog.append("failure: \(sample)")
        }
    }

    private func kindLabel(_ kind: RunKind) -> String {
        switch kind {
        case .scheduled: "scheduled"
        case .manual: "manual"
        case .preview: "preview"
        }
    }
}
