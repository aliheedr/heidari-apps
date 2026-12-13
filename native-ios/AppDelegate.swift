import UIKit
import Capacitor

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        ClinicNativeExperience.shared.attach(to: window)
        if let shortcutItem = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
            ClinicNativeExperience.shared.handleShortcut(type: shortcutItem.type)
        }
        return true
    }

    func applicationWillResignActive(_ application: UIApplication) {
        ClinicNativeExperience.shared.appWillResignActive()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        ClinicNativeExperience.shared.attach(to: window)
        ClinicNativeExperience.shared.appDidBecomeActive()
    }

    func application(_ application: UIApplication, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        ClinicNativeExperience.shared.handleShortcut(type: shortcutItem.type)
        completionHandler(true)
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        return ApplicationDelegateProxy.shared.application(app, open: url, options: options)
    }

    func application(_ application: UIApplication, continue userActivity: NSUserActivity, restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void) -> Bool {
        return ApplicationDelegateProxy.shared.application(application, continue: userActivity, restorationHandler: restorationHandler)
    }
}
