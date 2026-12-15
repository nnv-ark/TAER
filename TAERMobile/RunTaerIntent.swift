import AppIntents

/// Shortcuts entry point. It opens TAER and starts a manual run; the user creates any
/// personal automation (ADR 0005). iOS may require the device to be unlocked.
nonisolated struct RunTaerIntent: AppIntent {
    static let title: LocalizedStringResource = "Run TAER Now"
    static let description = IntentDescription(
        "Scan the iCloud Drive folders you granted TAER and move untouched files to the cloud, oldest first."
    )
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await MainActor.run {
            MobileModel.shared.start()
            MobileModel.shared.run(kind: .manual)
        }
        return .result(dialog: "TAER is scanning your granted folders.")
    }
}

nonisolated struct TaerAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RunTaerIntent(),
            phrases: ["Run \(.applicationName)"],
            shortTitle: "Run TAER",
            systemImageName: "icloud"
        )
    }
}
