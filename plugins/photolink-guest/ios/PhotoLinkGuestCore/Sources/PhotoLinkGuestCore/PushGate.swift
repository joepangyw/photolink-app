import Foundation

/// When the app starts Firebase for push reminders: never at launch for a guest who hasn't allowed
/// notifications, so nothing reaches Firebase before they turn reminders on.
/// - At launch, only if they allowed notifications on an earlier launch.
/// - When they allow notifications (the page's requestPermissions), or the page asks for this
///   phone's token (getToken).
/// - Never without the Firebase config file.
/// `start` (configure Firebase, register with Apple for push) runs at most once. A token needs Apple's
/// push address first, so `tokenWanted` waits for it, up to a time limit.
public final class PushGate: @unchecked Sendable {
    public enum Permission: Sendable {
        case notDetermined
        case denied
        case allowed
    }

    private let hasConfig: Bool
    private let start: () -> Void
    private let lock = NSLock()
    private let apnsAnswered = DispatchSemaphore(value: 0)
    private var startedOnce = false
    private var apnsToken = false
    private var apnsFailed = false

    public init(hasConfig: Bool, start: @escaping () -> Void) {
        self.hasConfig = hasConfig
        self.start = start
    }

    public var started: Bool {
        lock.lock(); defer { lock.unlock() }
        return startedOnce
    }

    /// At launch, with the phone's notification permission
    public func launched(permission: Permission) {
        if permission == .allowed { startOnce() }
    }

    /// The guest answered the notification prompt
    public func permissionAnswered(granted: Bool) {
        if granted { startOnce() }
    }

    /// The page asks for this phone's token: starts Firebase if needed, then waits (up to `timeout`
    /// seconds) for Apple's push address. Whether a token can be asked for now.
    public func tokenWanted(timeout: TimeInterval) -> Bool {
        guard startOnce() else { return false }
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            lock.lock()
            let known = apnsToken
            let failed = apnsFailed
            lock.unlock()
            if known { return true }
            if failed { return false }
            let left = deadline.timeIntervalSinceNow
            if left <= 0 { return false }
            _ = apnsAnswered.wait(timeout: .now() + left)
        }
    }

    /// Apple gave this phone's push address (and Firebase has it)
    public func apnsTokenArrived() {
        lock.lock()
        apnsToken = true
        apnsFailed = false
        lock.unlock()
        apnsAnswered.signal()
    }

    /// Apple couldn't register this phone for push
    public func apnsTokenFailed() {
        lock.lock()
        apnsFailed = !apnsToken
        lock.unlock()
        apnsAnswered.signal()
    }

    /// Starts once, if the config file is there: whether it has started
    @discardableResult
    private func startOnce() -> Bool {
        guard hasConfig else { return false }
        lock.lock()
        let first = !startedOnce
        startedOnce = true
        lock.unlock()
        if first { start() }
        return true
    }
}
