import UIKit

final class MobileAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        BackgroundScheduler.register()
        MobileModel.shared.start()
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        MobileModel.shared.scheduleBackground()
    }
}
