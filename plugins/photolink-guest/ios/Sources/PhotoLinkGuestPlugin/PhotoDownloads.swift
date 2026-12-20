import Foundation
import ImageIO
import PhotoLinkGuestCore
import UniformTypeIdentifiers

/// Fetches photos into a folder of the app's, named PhotoLink-<date>-<nn>, a few at a time. Redirects
/// are followed only to PhotoLink's photo hosts, and only real images are kept.
enum PhotoDownloads {
    /// How many photos are fetched side by side
    static let atOnce = 4

    /// Each photo's file, in the order asked, or nil where it couldn't be fetched
    static func fetch(_ urls: [URL], into folder: URL, date: Date = Date()) async -> [URL?] {
        var files = [URL?](repeating: nil, count: urls.count)
        let guardian = RedirectGuard()
        let names = urls.indices.map { PhotoFiles.fileName(index: $0, count: urls.count, date: date) }
        await withTaskGroup(of: (Int, URL?).self) { group in
            var next = 0
            while next < min(atOnce, urls.count) {
                start(next, urls[next], folder.appendingPathComponent(names[next]), guardian, in: &group)
                next += 1
            }
            while let done = await group.next() {
                files[done.0] = done.1
                if next < urls.count {
                    start(next, urls[next], folder.appendingPathComponent(names[next]), guardian, in: &group)
                    next += 1
                }
            }
        }
        return files
    }

    private static func start(_ index: Int, _ url: URL, _ file: URL, _ guardian: RedirectGuard, in group: inout TaskGroup<(Int, URL?)>) {
        group.addTask { (index, await one(url, to: file, guardian)) }
    }

    /// One photo, moved to `file` (its extension changed if it isn't a JPEG), or nil
    private static func one(_ url: URL, to file: URL, _ guardian: RedirectGuard) async -> URL? {
        do {
            let (temp, response) = try await URLSession.shared.download(from: url, delegate: guardian)
            defer { try? FileManager.default.removeItem(at: temp) }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            // Only a real image (Google Drive can answer with a web page)
            guard let source = CGImageSourceCreateWithURL(temp as CFURL, nil), CGImageSourceGetCount(source) > 0,
                  let foundType = CGImageSourceGetType(source) else { return nil }
            let type = foundType as String
            var target = file
            if let ext = UTType(type)?.preferredFilenameExtension, ext != "jpeg", ext != "jpg" {
                target = file.deletingPathExtension().appendingPathExtension(ext)
            }
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: temp, to: target)
            return target
        } catch {
            return nil
        }
    }
}

/// Follows a redirect only to another of PhotoLink's photo addresses (Google Drive's download goes on
/// to drive.usercontent.google.com)
final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let url = request.url, PhotoFiles.allowed(url) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }
}
