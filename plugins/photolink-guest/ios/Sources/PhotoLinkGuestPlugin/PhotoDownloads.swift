import Foundation
import ImageIO
import PhotoLinkGuestCore
import UniformTypeIdentifiers

/// Fetches photos into a folder of the app's, named PhotoLink-<date>-<nn>, a few at a time, within the
/// call's DownloadBudget (PhotoFetcher: size and time caps, redirects only to PhotoLink's photo hosts).
/// Only real images are kept.
enum PhotoDownloads {
    /// How many photos are fetched side by side
    static let atOnce = 4

    /// Each photo's file, in the order asked, or nil where it couldn't be fetched
    static func fetch(_ urls: [URL], into folder: URL, budget: DownloadBudget, date: Date = Date()) async -> [URL?] {
        let fetcher = PhotoFetcher(budget: budget)
        defer { fetcher.finish() }
        var files = [URL?](repeating: nil, count: urls.count)
        let names = urls.indices.map { PhotoFiles.fileName(index: $0, count: urls.count, date: date) }
        await withTaskGroup(of: (Int, URL?).self) { group in
            var next = 0
            while next < min(atOnce, urls.count) {
                start(next, urls[next], folder.appendingPathComponent(names[next]), fetcher, in: &group)
                next += 1
            }
            while let done = await group.next() {
                files[done.0] = done.1
                if next < urls.count {
                    start(next, urls[next], folder.appendingPathComponent(names[next]), fetcher, in: &group)
                    next += 1
                }
            }
        }
        return files
    }

    private static func start(_ index: Int, _ url: URL, _ file: URL, _ fetcher: PhotoFetcher, in group: inout TaskGroup<(Int, URL?)>) {
        group.addTask {
            guard let fetched = await fetcher.fetch(url, to: file) else { return (index, nil) }
            return (index, image(fetched))
        }
    }

    /// The fetched file if it's a real image (Google Drive can answer with a web page), its extension
    /// changed if it isn't a JPEG; otherwise it's removed
    private static func image(_ file: URL) -> URL? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetCount(source) > 0,
              let foundType = CGImageSourceGetType(source) else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        guard let ext = UTType(foundType as String)?.preferredFilenameExtension, ext != "jpeg", ext != "jpg" else { return file }
        let renamed = file.deletingPathExtension().appendingPathExtension(ext)
        do {
            try? FileManager.default.removeItem(at: renamed)
            try FileManager.default.moveItem(at: file, to: renamed)
            return renamed
        } catch {
            return file
        }
    }
}
