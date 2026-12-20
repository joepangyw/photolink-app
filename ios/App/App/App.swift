import SwiftUI
import Capacitor

@main
struct CapacitorApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            // The page fills the whole screen, under the status bar and the home indicator. The
            // website pads its content with the safe-area insets (viewport-fit=cover on the app's
            // pages), so nothing sits under either; the page's own grey shows behind both.
            ZStack {
                Color(red: 0xF3 / 255, green: 0xF5 / 255, blue: 0xF8 / 255).ignoresSafeArea()
                CapacitorView().ignoresSafeArea()
            }
                .onOpenURL { url in
                    SceneDelegateProxy.shared.handle(openURL: url)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    SceneDelegateProxy.shared.handle(userActivity: activity)
                }
        }
    }
}
