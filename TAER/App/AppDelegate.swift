import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var setupWindow: NSWindow?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        if model.shouldShowSetupOnLaunch {
            showSetupWindow()
        }
    }

    func showSetupWindow() {
        if let setupWindow {
            setupWindow.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let view = SetupView(
            model: model,
            onClose: { [weak self] in
                self?.setupWindow?.close()
            })
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Set Up TAER"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        setupWindow = window
        model.markSetupShown()
    }
}
