import AVFoundation
import Capacitor
import Foundation
import UIKit

/// The bridge the website's /app page uses (src/config/guestBridge.js in the photoviewer repo):
/// scanCode, savePhotos and sharePhotos. The same as the Android plugin. The scanner is copied from
/// PhotoLink Upload's camera plugin.
@objc(PhotoLinkGuestPlugin)
public class PhotoLinkGuestPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "PhotoLinkGuestPlugin"
    public let jsName = "PhotoLinkGuest"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "scanCode", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "savePhotos", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "sharePhotos", returnType: CAPPluginReturnPromise),
    ]

    /// Reads a QR code with the phone's camera (the guest's receipt): resolves { value }, rejects
    /// "Cancelled" if the guest closes it.
    @objc func scanCode(_ call: CAPPluginCall) {
        let present = { [weak self] in
            guard let host = self?.bridge?.viewController else {
                call.reject("Couldn't open the camera.")
                return
            }
            let scanner = ScanViewController { outcome in
                switch outcome {
                case .code(let value): call.resolve(["value": value])
                case .cancelled: call.reject("Cancelled")
                case .cameraFailed: call.reject("Couldn't open the camera. Type your photo pass number instead.")
                }
            }
            host.present(scanner, animated: true)
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            DispatchQueue.main.async(execute: present)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { present() } else { call.reject("Camera access is off. Turn it on in Settings → PhotoLink, or type your photo pass number.") }
                }
            }
        default:
            call.reject("Camera access is off. Turn it on in Settings → PhotoLink, or type your photo pass number.")
        }
    }

    /// Saves photos to the phone's library ({ urls } → { saved }): comes in the next version of the app
    @objc func savePhotos(_ call: CAPPluginCall) {
        call.reject("Not yet")
    }

    /// The phone's share sheet with photos ({ urls }): comes in the next version of the app
    @objc func sharePhotos(_ call: CAPPluginCall) {
        call.reject("Not yet")
    }
}
