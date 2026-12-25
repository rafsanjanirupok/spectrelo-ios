import BackgroundTasks
import UIKit
import UserNotifications
import WidgetKit

/// Spectrelo Admin for iPhone and iPad: the admin website (spectrelo.com/admin) under Apple's own glass menus, with sales
/// widgets. It holds nothing of the admin itself; whoever opens it still signs in with a password and the authenticator.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private static let check = "com.spectrelo.admin.orders"

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.check, using: nil) { task in
            Self.checkLater()
            let work = Task {
                _ = await SalesNumbers.fetch(SalesKey.current)
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
        return true
    }

    /// iOS picks the moment, a quarter of an hour from now at the earliest.
    static func checkLater() {
        let request = BGAppRefreshTaskRequest(identifier: check)
        request.earliestBeginDate = .now + 15 * 60
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Also while the app is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let page = Self.page(response) else { return }
        await MainActor.run {
            UIApplication.shared.connectedScenes.compactMap { $0.delegate as? SceneDelegate }.first?.shell.web.open(page)
        }
    }

    static func page(_ response: UNNotificationResponse) -> String? { response.notification.request.content.userInfo["page"] as? String }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    let shell = ShellController()
    private var checking: Task<Void, Never>?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: scene)
        shell.web.start = Self.page(connectionOptions.urlContexts) ?? connectionOptions.notificationResponse.flatMap(AppDelegate.page) ?? "dashboard"
        window?.rootViewController = shell
        window?.makeKeyAndVisible()
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let page = Self.page(URLContexts) { shell.web.open(page) }
    }

    /// Fresh numbers on the Home Screen when the admin leaves the app.
    func sceneDidEnterBackground(_ scene: UIScene) {
        checking?.cancel()
        AppDelegate.checkLater()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// While the app is open it looks every minute.
    func sceneDidBecomeActive(_ scene: UIScene) {
        checking?.cancel()
        checking = Task {
            while !Task.isCancelled {
                if let key = SalesKey.current { _ = await SalesNumbers.fetch(key) }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    /// Any app can send a link like this one, so it only ever names one of these pages.
    private static func page(_ links: Set<UIOpenURLContext>) -> String? {
        links.first { $0.url.scheme == "spectrelo-admin" }?.url.host().flatMap { ["dashboard", "orders"].contains($0) ? $0 : nil }
    }
}
