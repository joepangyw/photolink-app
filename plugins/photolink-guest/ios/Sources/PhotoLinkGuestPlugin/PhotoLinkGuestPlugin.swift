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

    /// The checked addresses of a save or share (a list of strings, at most 50, every one on
    /// PhotoLink's photo hosts), or nil after rejecting the call
    private func urls(of call: CAPPluginCall) -> [URL]? {
        guard let list = call.getArray("urls", String.self) else {
            call.reject("These photos can't be saved from here.")
            return nil
        }
        do {
            return try PhotoFiles.checked(list)
        } catch {
            call.reject((error as? PhotoFiles.Refused)?.message ?? "These photos can't be saved from here.")
            return nil
        }
    }

    /// Saves photos to the phone's Photos ({ urls } → { saved }), asking only to add photos (never to
    /// see the library). Rejects PhotoFiles.photosDenied (code PHOTOS_DENIED) when that's refused.
    /// When some couldn't be saved (fetch failed, or a size or time limit was reached), the ones
    /// fetched are still saved and it rejects with what happened (code SAVE_FAILED, data { saved, total }).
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
                let budget = DownloadBudget()
                let saved = await Self.save(urls, budget)
                if saved == urls.count {
                    call.resolve(["saved": saved])
                } else {
                    call.reject(budget.failureMessage(saved: saved, total: urls.count), "SAVE_FAILED", nil, ["saved": saved, "total": urls.count])
                }
            }
        }
    }

    /// The phone's share sheet with the photos ({ urls }), fetched to the app's cache first (and
    /// deleted when the sheet closes). Shares the photos that could be fetched. Rejects "Cancelled"
    /// when the guest closes it without sharing.
    @objc func sharePhotos(_ call: CAPPluginCall) {
        guard let urls = urls(of: call) else { return }
        if urls.isEmpty {
            call.resolve()
            return
        }
        Task {
            let shares = FileManager.default.temporaryDirectory.appendingPathComponent("PhotoLinkShare", isDirectory: true)
            // Anything left from an earlier share goes; this one's photos are in their own folder
            try? FileManager.default.removeItem(at: shares)
            let folder = shares.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let budget = DownloadBudget()
            let files = await PhotoDownloads.fetch(urls, into: folder, budget: budget).compactMap { $0 }
            guard !files.isEmpty else {
                try? FileManager.default.removeItem(at: folder)
                call.reject(budget.worst == nil ? "Couldn't get the photos. Check you're online and try again." : budget.failureMessage(saved: 0, total: urls.count))
                return
            }
            await MainActor.run { self.presentShareSheet(files, folder, call) }
        }
    }

    @MainActor
    private func presentShareSheet(_ files: [URL], _ folder: URL, _ call: CAPPluginCall) {
        var settled = false
        let settle: (String?) -> Void = { failure in
            guard !settled else { return }
            settled = true
            try? FileManager.default.removeItem(at: folder)
            if let failure { call.reject(failure) } else { call.resolve() }
        }
        // The sheet goes on top of whatever is showing; not over another sheet or an alert, or while
        // a screen is still coming or going
        guard var top = bridge?.viewController else {
            settle("Couldn't open sharing. Try again.")
            return
        }
        while let shown = top.presentedViewController { top = shown }
        if top is UIActivityViewController || top is UIAlertController || top.isBeingPresented || top.isBeingDismissed {
            settle("Couldn't open sharing. Try again.")
            return
        }
        let sheet = UIActivityViewController(activityItems: files, applicationActivities: nil)
        // iPad shows it as a popover: from the middle of the screen, with no arrow
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        sheet.completionWithItemsHandler = { _, completed, _, error in
            if completed {
                settle(nil)
            } else if error != nil {
                settle("Couldn't share the photos. Try again.")
            } else {
                settle("Cancelled")
            }
        }
        top.present(sheet, animated: true)
        // If the sheet didn't come up, say so rather than leave the page waiting
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if sheet.presentingViewController == nil, !sheet.isBeingPresented { settle("Couldn't open sharing. Try again.") }
        }
    }

    /// Fetches the photos (within the budget) and adds each one fetched to Photos, in order: how many
    /// were added
    private static func save(_ urls: [URL], _ budget: DownloadBudget) async -> Int {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PhotoLinkSave-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var saved = 0
        for file in await PhotoDownloads.fetch(urls, into: folder, budget: budget) {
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
