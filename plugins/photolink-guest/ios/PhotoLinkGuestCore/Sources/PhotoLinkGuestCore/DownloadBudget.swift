import Foundation

/// A limit a save or share ran into
public enum DownloadLimit: Int, Equatable, Sendable {
    // In order of what's said first
    case tooSlow = 1
    case photoTooLarge = 2
    case tooMuch = 3
}

/// How much one save or share may fetch: 40 MB a photo and 500 MB in all, counted as the bytes
/// arrive; 60 seconds a photo, from its start to its end, and 5 minutes in all. The same as the
/// Android plugin's DownloadBudget.java.
public final class DownloadBudget: @unchecked Sendable {
    public struct Limits: Sendable {
        public var maxPhotoBytes: Int64
        public var maxCallBytes: Int64
        public var maxPhotoSeconds: TimeInterval
        public var maxCallSeconds: TimeInterval

        public init(maxPhotoBytes: Int64, maxCallBytes: Int64, maxPhotoSeconds: TimeInterval, maxCallSeconds: TimeInterval) {
            self.maxPhotoBytes = maxPhotoBytes
            self.maxCallBytes = maxCallBytes
            self.maxPhotoSeconds = maxPhotoSeconds
            self.maxCallSeconds = maxCallSeconds
        }

        public static let standard = Limits(maxPhotoBytes: 40 * 1024 * 1024, maxCallBytes: 500 * 1024 * 1024, maxPhotoSeconds: 60, maxCallSeconds: 300)
    }

    public let limits: Limits
    public let started: Date
    private let lock = NSLock()
    private var callBytes: Int64 = 0
    private var worstSoFar: DownloadLimit?

    public init(limits: Limits = .standard, started: Date = Date()) {
        self.limits = limits
        self.started = started
    }

    /// A counter for one photo's bytes
    public func photo() -> PhotoCounter { PhotoCounter(budget: self) }

    /// The most serious limit reached so far
    public var worst: DownloadLimit? {
        lock.lock(); defer { lock.unlock() }
        return worstSoFar
    }

    public func note(_ limit: DownloadLimit) {
        lock.lock(); defer { lock.unlock() }
        if (worstSoFar?.rawValue ?? 0) < limit.rawValue { worstSoFar = limit }
    }

    /// Seconds left for a photo started at `photoStarted`: its own minute, or what's left of the call
    public func timeLeft(photoStarted: Date, now: Date) -> TimeInterval {
        min(limits.maxPhotoSeconds - now.timeIntervalSince(photoStarted), callTimeLeft(now: now))
    }

    public func callTimeLeft(now: Date) -> TimeInterval {
        limits.maxCallSeconds - now.timeIntervalSince(started)
    }

    /// Nothing more is fetched: the call is over its bytes or its time
    public func stopped(now: Date) -> Bool {
        worst == .tooMuch || callTimeLeft(now: now) <= 0
    }

    /// What a save that didn't save every photo says
    public func failureMessage(saved: Int, total: Int) -> String {
        switch worst {
        case .tooMuch: return "Too many photos at once."
        case .photoTooLarge: return "A photo was too large to save."
        default: return PhotoFiles.saveFailure(saved: saved, total: total)
        }
    }

    /// Adds bytes to the call's total: whether it's still within its cap
    fileprivate func addToCall(_ count: Int64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if worstSoFar == .tooMuch { return false }
        callBytes += count
        if callBytes > limits.maxCallBytes {
            worstSoFar = .tooMuch
            return false
        }
        return true
    }
}

/// One photo's bytes, counted against its cap and the call's
public final class PhotoCounter: @unchecked Sendable {
    private let budget: DownloadBudget
    public private(set) var bytes: Int64 = 0

    fileprivate init(budget: DownloadBudget) {
        self.budget = budget
    }

    /// Counts bytes that arrived: nil to go on, or the limit they passed
    public func add(_ count: Int64) -> DownloadLimit? {
        bytes += count
        if bytes > budget.limits.maxPhotoBytes {
            budget.note(.photoTooLarge)
            return .photoTooLarge
        }
        return budget.addToCall(count) ? nil : .tooMuch
    }
}
