import AVFoundation
import Capacitor
import Foundation
import Photos
import PhotoLinkGuestCore
import UIKit

/// The bridge the website's /app page uses (src/config/guestBridge.js in the photoviewer repo):
/// scanCode, savePhotos and sharePhotos. The same as the Android plugin. The scanner is copied from
/// PhotoLink Upload's camera plugin. Photos are fetched only from PhotoLink's photo hosts
/// (PhotoLinkGuestCore's PhotoFiles).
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

    /// The checked addresses of a save or share, or nil after rejecting the call
    private func urls(of call: CAPPluginCall) -> [URL]? {
        do {
            return try PhotoFiles.checked(call.getArray("urls", String.self) ?? [])
        } catch {
            call.reject((error as? PhotoFiles.Refused)?.message ?? "These photos can't be saved from here.")
            return nil
        }
    }

    /// Saves photos to the phone's Photos ({ urls } → { saved }), asking only to add photos (never to
    /// see the library). Rejects PhotoFiles.photosDenied (code PHOTOS_DENIED) when that's refused, and
    /// says how many were saved when some couldn't be (code SAVE_FAILED, data { saved, total }).
    @objc func savePhotos(_ call: CAPPluginCall) {
        guard let urls = urls(of: call) else { return }
        if urls.isEmpty {
            call.resolve(["saved": 0])
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                call.reject(PhotoFiles.photosDenied, "PHOTOS_DENIED")
                return
            }
            Task {
                let saved = await Self.save(urls)
                if saved == urls.count {
                    call.resolve(["saved": saved])
                } else {
                    call.reject(PhotoFiles.saveFailure(saved: saved, total: urls.count), "SAVE_FAILED", nil, ["saved": saved, "total": urls.count])
                }
            }
        }
    }

    /// The phone's share sheet with the photos ({ urls }), fetched to the app's cache first. Rejects
    /// "Cancelled" when the guest closes it without sharing.
    @objc func sharePhotos(_ call: CAPPluginCall) {
        guard let urls = urls(of: call) else { return }
        if urls.isEmpty {
            call.resolve()
            return
        }
        Task {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PhotoLinkShare", isDirectory: true)
            // Only the latest share's photos are kept
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let files = await PhotoDownloads.fetch(urls, into: folder).compactMap { $0 }
            guard !files.isEmpty else {
                call.reject("Couldn't get the photos. Check you're online and try again.")
                return
            }
            await MainActor.run { self.presentShareSheet(files, call) }
        }
    }

    @MainActor
    private func presentShareSheet(_ files: [URL], _ call: CAPPluginCall) {
        guard let host = bridge?.viewController else {
            call.reject("Couldn't open sharing.")
            return
        }
        let sheet = UIActivityViewController(activityItems: files, applicationActivities: nil)
        // iPad shows it as a popover: from the middle of the screen, with no arrow
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = host.view
            popover.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        sheet.completionWithItemsHandler = { _, completed, _, error in
            if completed {
                call.resolve()
            } else if error != nil {
                call.reject("Couldn't share the photos. Try again.")
            } else {
                call.reject("Cancelled")
            }
        }
        host.present(sheet, animated: true)
    }

    /// Fetches the photos and adds each one to Photos, in order: how many were added
    private static func save(_ urls: [URL]) async -> Int {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PhotoLinkSave-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var saved = 0
        for file in await PhotoDownloads.fetch(urls, into: folder) {
            guard let file else { continue }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = file.lastPathComponent
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: file, options: options)
                }
                saved += 1
            } catch {
                // counted as not saved
            }
        }
        return saved
    }
}
