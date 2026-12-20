import XCTest
@testable import PhotoLinkGuestCore

/// A PushGate with a clock and timers the test moves by hand, counting starts and registrations
final class GateHarness {
    var clock = Date(timeIntervalSince1970: 1_797_732_000)
    var timers: [(at: Date, fire: () -> Void)] = []
    var starts = 0
    var registrations = 0
    var gate: PushGate!

    init(hasConfig: Bool = true) {
        gate = PushGate(
            hasConfig: hasConfig,
            waitLimit: 10,
            now: { [unowned self] in self.clock },
            schedule: { [unowned self] delay, fire in self.timers.append((at: self.clock.addingTimeInterval(delay), fire: fire)) },
            start: { [unowned self] in self.starts += 1 },
            register: { [unowned self] in self.registrations += 1 }
        )
    }

    /// Moves the clock on, firing the timers that come due
    func wait(_ seconds: TimeInterval) {
        clock = clock.addingTimeInterval(seconds)
        let due = timers.filter { $0.at <= clock }
        timers.removeAll { $0.at <= clock }
        due.forEach { $0.fire() }
    }

    /// Asks for the token; the answers it gets (more than one would be a bug)
    func ask(permission: PushGate.Permission = .allowed) -> Answers {
        let answers = Answers()
        gate.tokenWanted(permission: permission) { answers.list.append($0) }
        return answers
    }
}

final class Answers {
    var list: [PushGate.TokenAnswer] = []
}

final class PushGateTests: XCTestCase {
    func testALaunchWithoutPermissionStartsNoFirebase() {
        let undecided = GateHarness()
        undecided.gate.launched(permission: .notDetermined)
        let refused = GateHarness()
        refused.gate.launched(permission: .denied)
        for h in [undecided, refused] {
            XCTAssertFalse(h.gate.started)
            XCTAssertEqual(h.starts, 0)
            XCTAssertEqual(h.registrations, 0)
        }
    }

    func testALaunchAfterAnEarlierYesStartsFirebaseOnce() {
        let h = GateHarness()
        h.gate.launched(permission: .allowed)
        h.gate.launched(permission: .allowed)
        XCTAssertTrue(h.gate.started)
        XCTAssertEqual(h.starts, 1)
        XCTAssertEqual(h.registrations, 1)
    }

    func testAllowingNotificationsStartsFirebaseAndSayingNoDoesNot() {
        let refused = GateHarness()
        refused.gate.permissionAnswered(granted: false)
        XCTAssertEqual(refused.starts, 0)

        let allowed = GateHarness()
        allowed.gate.permissionAnswered(granted: true)
        allowed.gate.permissionAnswered(granted: true)
        XCTAssertEqual(allowed.starts, 1)
        XCTAssertEqual(allowed.registrations, 1)
    }

    func testWithoutTheConfigFileNothingEverStarts() {
        let h = GateHarness(hasConfig: false)
        h.gate.launched(permission: .allowed)
        h.gate.permissionAnswered(granted: true)
        let answers = h.ask()
        XCTAssertEqual(answers.list, [.noPush])
        XCTAssertEqual(h.starts, 0)
        XCTAssertEqual(h.registrations, 0)
    }

    func testTheTokenIsNotAskedForWithoutPermission() {
        for permission in [PushGate.Permission.notDetermined, .denied] {
            let h = GateHarness()
            let answers = h.ask(permission: permission)
            XCTAssertEqual(answers.list, [.notAllowed])
            XCTAssertFalse(h.gate.started)
            XCTAssertEqual(h.starts, 0)
            XCTAssertEqual(h.registrations, 0)
        }
    }

    func testAskingForTheTokenStartsFirebaseAndAnswersAtOnceWhenApplesAddressIsIn() {
        let h = GateHarness()
        let first = h.ask()
        XCTAssertEqual(h.starts, 1)
        XCTAssertEqual(first.list, [], "waits for Apple's push address, without holding the caller")
        h.gate.apnsTokenArrived()
        XCTAssertEqual(first.list, [.ready])
        XCTAssertEqual(h.ask().list, [.ready])
        XCTAssertEqual(h.starts, 1)
        XCTAssertEqual(h.registrations, 1)
    }

    func testSeveralWaitersAllResolveOnceWhenTheTokenArrives() {
        let h = GateHarness()
        h.gate.permissionAnswered(granted: true)
        let waiting = (0..<3).map { _ in h.ask() }
        XCTAssertTrue(waiting.allSatisfy { $0.list.isEmpty })
        h.gate.apnsTokenArrived()
        h.gate.apnsTokenArrived()
        h.wait(20)
        XCTAssertTrue(waiting.allSatisfy { $0.list == [.ready] })
    }

    func testEveryWaiterIsRefusedOnceAtTheDeadline() {
        let h = GateHarness()
        let first = h.ask()
        let second = h.ask()
        h.wait(9.9)
        XCTAssertEqual(first.list, [])
        h.wait(0.2)
        XCTAssertEqual(first.list, [.timedOut])
        XCTAssertEqual(second.list, [.timedOut])
        h.gate.apnsTokenArrived()
        XCTAssertEqual(first.list, [.timedOut])
    }

    func testOneDeadlinePerStartSoALaterCallWaitsOnlyForWhatsLeft() {
        let h = GateHarness()
        h.gate.permissionAnswered(granted: true)
        h.wait(6)
        let later = h.ask()
        h.wait(3.9)
        XCTAssertEqual(later.list, [])
        h.wait(0.2)
        XCTAssertEqual(later.list, [.timedOut], "answered 4 s after the call, at the start's deadline")
        // A retry straight after is answered at once rather than waiting again
        XCTAssertEqual(h.ask().list, [.timedOut])
        XCTAssertEqual(h.registrations, 1)
    }

    func testARegistrationFailureRefusesEveryWaiter() {
        let h = GateHarness()
        let first = h.ask()
        let second = h.ask()
        h.gate.apnsTokenFailed()
        XCTAssertEqual(first.list, [.failed])
        XCTAssertEqual(second.list, [.failed])
        h.wait(20)
        XCTAssertEqual(first.list, [.failed])
    }

    func testAfterAFailureTheNextCallRegistersAgainWithAFreshDeadline() {
        let h = GateHarness()
        _ = h.ask()
        h.wait(8)
        h.gate.apnsTokenFailed()
        let retry = h.ask()
        XCTAssertEqual(h.registrations, 2)
        XCTAssertEqual(h.starts, 1)
        h.wait(9.9)
        XCTAssertEqual(retry.list, [], "a fresh 10 s from the new registration")
        h.gate.apnsTokenArrived()
        XCTAssertEqual(retry.list, [.ready])
    }

    func testALaunchRegistrationThatTimesOutWithNoOneWaitingDoesNotRefuseTheFirstCall() {
        let h = GateHarness()
        h.gate.launched(permission: .allowed)
        h.wait(10.1)
        // The page's first register() comes just after: it waits for a fresh registration
        let first = h.ask()
        XCTAssertEqual(first.list, [])
        XCTAssertEqual(h.registrations, 2)
        h.wait(9.9)
        XCTAssertEqual(first.list, [])
        h.gate.apnsTokenArrived()
        XCTAssertEqual(first.list, [.ready])
    }

    func testAfterATimeoutALaterTryRegistersAgain() {
        let h = GateHarness()
        _ = h.ask()
        h.wait(10.1)
        h.wait(30)
        let later = h.ask()
        XCTAssertEqual(h.registrations, 2)
        XCTAssertEqual(later.list, [])
        h.gate.apnsTokenArrived()
        XCTAssertEqual(later.list, [.ready])
    }
}
