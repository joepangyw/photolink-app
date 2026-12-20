import UIKit
import Capacitor
import FirebaseCore
import FirebaseMessagingPlugin

/// Push reminders need Firebase's config file (GoogleService-Info.plist, added by the owner). Without
/// it the app runs as before with no push: Firebase isn't started, and the page isn't offered
/// FirebaseMessaging (PhotoLinkBridgeViewController), so it shows "Reminders come in the PhotoLink app."
enum PushSetup {
    static let available = Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil
}

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if PushSetup.available {
            FirebaseApp.configure()
        }
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        ApplicationDelegateProxy.shared.application(application, supportedInterfaceOrientationsFor: window)
    }

    // Apple's push address for this phone goes to the FirebaseMessaging plugin, which hands it to
    // Firebase; the page only ever sees Firebase's registration token (getToken)
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        NotificationCenter.default.post(name: .capacitorDidRegisterForRemoteNotifications, object: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NotificationCenter.default.post(name: .capacitorDidFailToRegisterForRemoteNotifications, object: error)
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        FirebaseMessagingPlugin.handleRemoteNotificationReceived(userInfo, completionHandler: completionHandler)
    }
}
