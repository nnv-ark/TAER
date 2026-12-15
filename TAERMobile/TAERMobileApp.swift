import SwiftUI

@main
struct TAERMobileApp: App {
    @UIApplicationDelegateAdaptor(MobileAppDelegate.self) private var appDelegate
    @State private var model = MobileModel.shared

    var body: some Scene {
        WindowGroup {
            MobileRootView(model: model)
        }
    }
}
