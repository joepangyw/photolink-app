import UIKit
import UserNotifications
import Capacitor
import FirebaseCore
import FirebaseMessaging
import FirebaseMessagingPlugin
import PhotoLinkGuestCore

/// Push reminders need Firebase's config file (GoogleService-Info.plist, added by the owner). Without
/// it the app runs as before with no push: Firebase is never started, and the page isn't offered
/// FirebaseMessaging (PhotoLinkBridgeViewController), so it shows "Reminders come in the PhotoLink app."
///
/// With it, nothing reaches Firebase before the guest turns reminders on (PushGate): Firebase is
/// started, and the phone registered with Apple for push, only when they allow notifications (the
/// page's requestPermissions) or the page asks for this phone's token (getToken), or at launch if they
/// allowed notifications on an earlier launch. The FirebaseMessaging plugin is patched so it starts
/// neither itself (patches/@capacitor-firebase+messaging+9.0.0.patch), and Firebase's own app delegate
/// proxy is off (Info.plist FirebaseAppDelegateProxyEnabled).
enum PushSetup {
    static let available = Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil

    static let gate = PushGate(
        hasConfig: available,
        waitLimit: 10,
        start: {
            DispatchQueue.main.async {
                if FirebaseApp.app() == nil { FirebaseApp.configure() }
                NotificationCenter.default.post(name: Notification.Name("PhotoLinkFirebaseStarted"), object: nil)
            }
        },
        register: {
            // After start's work on the main queue, so Firebase is up before Apple's address arrives
            DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() }
        }
    )

    /// The phone's notification permission, as PushGate counts it
    static func permission(_ done: @escaping (PushGate.Permission) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: done(.allowed)
            case .denied: done(.denied)
            default: done(.notDetermined)
            }
        }
    }

    /// Listens for the patched plugin, and starts Firebase at launch only after an earlier yes
    static func launch() {
        let center = NotificationCenter.default
        center.addObserver(forName: Notification.Name("PhotoLinkPushPermission"), object: nil, queue: nil) { note in
            gate.permissionAnswered(granted: note.userInfo?["granted"] as? Bool == true)
        }
        // getToken hands over its own continuation and returns at once: Capacitor runs every plugin
        // call on one queue, which must never wait here. The continuation runs once, maybe seconds
        // later, with nil to go on or the reason to refuse.
        center.addObserver(forName: Notification.Name("PhotoLinkPushTokenWanted"), object: nil, queue: nil) { note in
            guard let proceed = note.userInfo?["proceed"] as? (String?) -> Void else { return }
            permission { allowed in
                gate.tokenWanted(permission: allowed) { answer in
                    switch answer {
                    case .ready, .noPush: proceed(nil) // .noPush: the plugin refuses as unavailable
                    case .notAllowed: proceed("Notifications aren't allowed for PhotoLink.")
                    case .failed, .timedOut: proceed("Reminders couldn't be set up on this phone just now. Try again.")
                    }
                }
            }
        }
        guard available else { return }
        permission { gate.launched(permission: $0) }
    }
}

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        PushSetup.launch()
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

    // Apple's push address for this phone goes to Firebase (only ever asked for once Firebase has
    // started); the page only ever sees Firebase's registration token (getToken)
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        if FirebaseApp.app() != nil {
            Messaging.messaging().apnsToken = deviceToken
        }
        NotificationCenter.default.post(name: .capacitorDidRegisterForRemoteNotifications, object: deviceToken)
        PushSetup.gate.apnsTokenArrived()
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NotificationCenter.default.post(name: .capacitorDidFailToRegisterForRemoteNotifications, object: error)
        PushSetup.gate.apnsTokenFailed()
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        FirebaseMessagingPlugin.handleRemoteNotificationReceived(userInfo, completionHandler: completionHandler)
    }
}
