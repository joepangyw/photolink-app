import SwiftUI
import Capacitor
import WebKit

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        PhotoLinkBridgeViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}

/// The app's Capacitor screen. Without Firebase's config file there is no push, so the page isn't
/// offered the FirebaseMessaging plugin: the website's guestBridge then has no `push`, and the page
/// says "Reminders come in the PhotoLink app." instead of offering reminders that can't work.
class PhotoLinkBridgeViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        guard !PushSetup.available, let contentController = bridge?.webView?.configuration.userContentController else { return }
        // Runs after the plugins' own scripts (added as the bridge loaded), at the start of every page
        let hidePush = """
            (function (w) {
              var c = w.Capacitor;
              if (!c) return;
              if (c.Plugins) delete c.Plugins.FirebaseMessaging;
              if (Array.isArray(c.PluginHeaders)) {
                c.PluginHeaders = c.PluginHeaders.filter(function (h) { return !h || h.name !== 'FirebaseMessaging'; });
              }
            })(window);
            """
        contentController.addUserScript(WKUserScript(source: hidePush, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
}
