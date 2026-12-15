@preconcurrency import BackgroundTasks
import Foundation
import os

/// Best-effort iOS background execution (ADR 0005). The system chooses the actual launch
/// time; scheduling a request is not a promise that it runs at 03:00.
nonisolated enum BackgroundScheduler {
    static let identifier = "is.nnv.taer.processing"

    private static let logger = Logger(subsystem: "is.nnv.taer", category: "background")

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let processing = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let runTask = Task { @MainActor in
                let success = await MobileModel.shared.runInBackground()
                processing.setTaskCompleted(success: success)
            }
            processing.expirationHandler = {
                runTask.cancel()
            }
        }
    }

    static func schedule(at date: Date) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.earliestBeginDate = date
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false
        do {
            try BGTaskScheduler.shared.submit(request)
            logger.info("background request earliest=\(date, privacy: .public)")
        } catch {
            logger.error("could not schedule background request: \(error.localizedDescription, privacy: .private)")
        }
    }
}
