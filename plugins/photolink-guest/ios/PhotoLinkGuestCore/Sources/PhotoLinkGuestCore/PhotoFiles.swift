import Foundation

/// Which photo addresses the app fetches, the names saved photos get, and what a failed save says.
/// The same as the Android plugin's PhotoFiles.java.
public enum PhotoFiles {
    /// The most photos one save or share takes
    public static let maxPerCall = 50

    /// Where the download page's photos are (the website's framed-photo function): PhotoLink's photo
    /// storage, the site itself (sample photos), and Google Drive (photos with no frame; Drive answers
    /// drive.google.com/uc by sending the file from drive.usercontent.google.com)
    static let hosts: Set<String> = [
        "media.creativemedia.sg",
        "photolink.creativemedia.sg",
        "drive.usercontent.google.com",
    ]
    /// The older Firebase copies: only PhotoLink's own bucket
    static let firebaseHost = "firebasestorage.googleapis.com"
    static let firebasePath = "/v0/b/photo-viewer-5eccb.firebasestorage.app/"
    /// Google Drive's download address (not its pages)
    static let driveHost = "drive.google.com"
    static let drivePath = "/uc"

    public static let photosDenied = "Photos access is off. Turn it on in Settings → PhotoLink."

    /// A save or share the app won't do, with what to tell the guest
    public struct Refused: Error, Equatable {
        public let message: String
    }

    /// An https address on one of PhotoLink's photo hosts (no other port, no user name)
    public static func allowed(_ text: String) -> Bool {
        guard let parts = URLComponents(string: text), let url = parts.url else { return false }
        return allowed(url)
    }

    public static func allowed(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, parts.port == nil,
              let host = parts.host?.lowercased() else { return false }
        // No stepping out of a folder ("..")
        if parts.path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }) { return false }
        if hosts.contains(host) { return true }
        if host == firebaseHost { return parts.percentEncodedPath.hasPrefix(firebasePath) }
        if host == driveHost { return parts.percentEncodedPath == drivePath }
        return false
    }

    /// The addresses of one save or share: at most 50, every one allowed
    public static func checked(_ texts: [String]) throws -> [URL] {
        if texts.count > maxPerCall { throw Refused(message: "Choose up to \(maxPerCall) photos at a time.") }
        return try texts.map { text in
            // The address fetched is the one checked
            guard let url = URLComponents(string: text)?.url, allowed(url) else { throw Refused(message: "These photos can't be saved from here.") }
            return url
        }
    }

    /// A saved photo's name: PhotoLink-<the phone's date>-<its place from 01>.jpg
    public static func fileName(index: Int, count: Int, date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let digits = max(2, String(count).count)
        let number = String(index + 1)
        let padded = String(repeating: "0", count: max(0, digits - number.count)) + number
        return String(format: "PhotoLink-%04ld%02ld%02ld-", day.year ?? 0, day.month ?? 0, day.day ?? 0) + padded + ".jpg"
    }

    /// What a save that didn't save every photo says
    public static func saveFailure(saved: Int, total: Int) -> String {
        if saved > 0 { return "Saved \(saved) of \(total) photos. Try again for the rest." }
        return total == 1
            ? "Couldn't save the photo. Check you're online and try again."
            : "Couldn't save the photos. Check you're online and try again."
    }
}
