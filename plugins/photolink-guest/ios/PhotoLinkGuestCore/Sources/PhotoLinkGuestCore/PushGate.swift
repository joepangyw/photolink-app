import Foundation

/// When the app starts Firebase for push reminders: never at launch for a guest who hasn't allowed
/// notifications, so nothing reaches Firebase before they turn reminders on.
/// - At launch, only if they allowed notifications on an earlier launch.
/// - When they allow notifications (the page's requestPermissions), or the page asks for this
///   phone's token (getToken) and notifications are allowed.
/// - Never without the Firebase config file.
///
/// `start` (configure Firebase) runs at most once; `register` (ask Apple for this phone's push address)
/// runs with it, and again after a failed registration. A token needs Apple's address first, so
/// `tokenWanted` answers when it arrives, when registering fails, or at the registration's deadline
/// (one per registration, so a later call waits only for what's left), each waiter exactly once.
/// Nothing here blocks: the caller's queue (Capacitor's single bridge queue) goes straight on.
public final class PushGate: @unchecked Sendable {
    public enum Permission: Sendable {
        case notDetermined
        case denied
        case allowed
    }

    /// What `tokenWanted` answers
    public enum TokenAnswer: Equatable, Sendable {
        /// Apple's push address is in: the token can be asked for
        case ready
        /// The guest hasn't allowed notifications
        case notAllowed
        /// No Firebase config file in this build
        case noPush
        /// Apple couldn't register this phone for push
        case failed
        /// Apple didn't answer in time
        case timedOut
    }

    private enum Registration {
        case none
        case waiting(id: Int)
        case failed
        case timedOut(at: Date)
        case done
    }

    /// After a timeout that a caller waited through, a call this soon after is answered at once (the
    /// page's quick retries); a later one registers again
    public static let retryAfterTimeout: TimeInterval = 30

    private let hasConfig: Bool
    private let waitLimit: TimeInterval
    private let now: () -> Date
    private let schedule: (TimeInterval, @escaping () -> Void) -> Void
    private let start: () -> Void
    private let register: () -> Void
    private let lock = NSLock()
    private var startedOnce = false
    private var registration = Registration.none
    private var attempts = 0
    private var waiters: [(TokenAnswer) -> Void] = []

    public init(
        hasConfig: Bool,
        waitLimit: TimeInterval = 10,
        now: @escaping () -> Date = Date.init,
        schedule: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, fire in
            DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: fire)
        },
        start: @escaping () -> Void,
        register: @escaping () -> Void
    ) {
        self.hasConfig = hasConfig
        self.waitLimit = waitLimit
        self.now = now
        self.schedule = schedule
        self.start = start
        self.register = register
    }

    public var started: Bool {
        lock.lock(); defer { lock.unlock() }
        return startedOnce
    }

    /// At launch, with the phone's notification permission
    public func launched(permission: Permission) {
        if permission == .allowed { begin() }
    }

    /// The guest answered the notification prompt
    public func permissionAnswered(granted: Bool) {
        if granted { begin() }
    }

    /// The page asks for this phone's token. `done` is called once, maybe later, on any thread.
    public func tokenWanted(permission: Permission, done: @escaping (TokenAnswer) -> Void) {
        guard hasConfig else { return done(.noPush) }
        guard permission == .allowed else { return done(.notAllowed) }
        lock.lock()
        let firstStart = !startedOnce
        startedOnce = true
        var answer: TokenAnswer?
        var registerNow = false
        switch registration {
        case .done:
            answer = .ready
        case .waiting:
            waiters.append(done)
        case .none, .failed:
            registerNow = true
            waiters.append(done)
        case .timedOut(let at):
            if now().timeIntervalSince(at) >= PushGate.retryAfterTimeout {
                registerNow = true
                waiters.append(done)
            } else {
                answer = .timedOut
            }
        }
        let id = registerNow ? newRegistration() : 0
        lock.unlock()
        if firstStart { start() }
        if registerNow { registerAndTime(id) }
        if let answer { done(answer) }
    }

    /// Apple gave this phone's push address (and Firebase has it)
    public func apnsTokenArrived() {
        lock.lock()
        registration = .done
        let waiting = takeWaiters()
        lock.unlock()
        waiting.forEach { $0(.ready) }
    }

    /// Apple couldn't register this phone for push
    public func apnsTokenFailed() {
        lock.lock()
        if case .done = registration {
            lock.unlock()
            return
        }
        registration = .failed
        let waiting = takeWaiters()
        lock.unlock()
        waiting.forEach { $0(.failed) }
    }

    /// Starts Firebase and registers, once (the launch and permission paths)
    private func begin() {
        guard hasConfig else { return }
        lock.lock()
        let firstStart = !startedOnce
        startedOnce = true
        let id = firstStart ? newRegistration() : 0
        lock.unlock()
        guard firstStart else { return }
        start()
        registerAndTime(id)
    }

    /// Under the lock: a new registration, waiting
    private func newRegistration() -> Int {
        attempts += 1
        registration = .waiting(id: attempts)
        return attempts
    }

    private func registerAndTime(_ id: Int) {
        register()
        schedule(waitLimit) { [weak self] in self?.deadlinePassed(id) }
    }

    private func deadlinePassed(_ id: Int) {
        lock.lock()
        guard case .waiting(let current) = registration, current == id else {
            lock.unlock()
            return
        }
        let waiting = takeWaiters()
        // Only a timeout someone waited through refuses quick retries; one nobody waited for (a launch
        // registration) leaves the next call to register again
        registration = waiting.isEmpty ? .none : .timedOut(at: now())
        lock.unlock()
        waiting.forEach { $0(.timedOut) }
    }

    /// Under the lock: the waiters, each answered once
    private func takeWaiters() -> [(TokenAnswer) -> Void] {
        let waiting = waiters
        waiters = []
        return waiting
    }
}
