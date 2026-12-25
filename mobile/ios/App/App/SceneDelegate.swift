import UIKit
import Capacitor

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = ShellController()
        window?.makeKeyAndVisible()
        // The app was closed and is being opened from the Focus timer on the Lock Screen.
        if connectionOptions.urlContexts.contains(where: { Self.isFocus($0.url) }) { FocusCenter.shared.open(route: "/focus") }
        if connectionOptions.urlContexts.contains(where: { Self.isToday($0.url) }) { WidgetTaps.shared.open("/today") }
        SceneDelegateProxy.shared.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    private static func isFocus(_ url: URL) -> Bool { url.scheme == "spectrelo" && url.host == "focus" }
    private static func isToday(_ url: URL) -> Bool { url.scheme == "spectrelo" && url.host == "today" }

    func sceneDidBecomeActive(_ scene: UIScene) {
        FocusCenter.shared.checkEnd()
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        // The Focus timer on the Lock Screen and in the Dynamic Island opens the app here.
        if URLContexts.contains(where: { Self.isFocus($0.url) }) {
            FocusCenter.shared.open(route: "/focus")
            return
        }
        if URLContexts.contains(where: { Self.isToday($0.url) }) { return WidgetTaps.shared.open("/today") }
        SceneDelegateProxy.shared.scene(scene, openURLContexts: URLContexts)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }
}
