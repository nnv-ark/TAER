import SwiftUI

@main
struct TAERApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(
                model: appDelegate.model,
                showSetup: { appDelegate.showSetupWindow() }
            )
        } label: {
            Label("TAER", systemImage: "icloud")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: appDelegate.model)
        }
    }
}
