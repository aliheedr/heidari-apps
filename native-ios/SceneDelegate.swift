import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let shortcutItem = connectionOptions.shortcutItem {
            ClinicNativeExperience.shared.handleShortcut(type: shortcutItem.type)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        ClinicNativeExperience.shared.handleShortcut(type: shortcutItem.type)
        completionHandler(true)
    }

    func sceneWillResignActive(_ scene: UIScene) {
        ClinicNativeExperience.shared.appWillResignActive()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        ClinicNativeExperience.shared.appDidBecomeActive()
    }
}
