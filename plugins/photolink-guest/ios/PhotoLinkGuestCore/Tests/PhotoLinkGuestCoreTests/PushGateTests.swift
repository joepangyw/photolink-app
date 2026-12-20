import XCTest
@testable import PhotoLinkGuestCore

final class PushGateTests: XCTestCase {
    /// A gate whose start only counts
    func gate(hasConfig: Bool = true) -> (PushGate, () -> Int) {
        var starts = 0
        let lock = NSLock()
        let gate = PushGate(hasConfig: hasConfig) {
            lock.lock(); starts += 1; lock.unlock()
        }
        return (gate, { lock.lock(); defer { lock.unlock() }; return starts })
    }

    func testALaunchWithoutPermissionStartsNoFirebase() {
        let (undecided, undecidedStarts) = gate()
        undecided.launched(permission: .notDetermined)
        XCTAssertFalse(undecided.started)
        XCTAssertEqual(undecidedStarts(), 0)

        let (refused, refusedStarts) = gate()
        refused.launched(permission: .denied)
        XCTAssertFalse(refused.started)
        XCTAssertEqual(refusedStarts(), 0)
    }

    func testALaunchAfterAnEarlierYesStartsFirebaseOnce() {
        let (gate, starts) = gate()
        gate.launched(permission: .allowed)
        gate.launched(permission: .allowed)
        XCTAssertTrue(gate.started)
        XCTAssertEqual(starts(), 1)
    }

    func testAllowingNotificationsStartsFirebaseAndSayingNoDoesNot() {
        let (refused, refusedStarts) = gate()
        refused.permissionAnswered(granted: false)
        XCTAssertEqual(refusedStarts(), 0)

        let (allowed, allowedStarts) = gate()
        allowed.launched(permission: .notDetermined)
        allowed.permissionAnswered(granted: true)
        allowed.permissionAnswered(granted: true)
        XCTAssertTrue(allowed.started)
        XCTAssertEqual(allowedStarts(), 1)
    }

    func testAskingForTheTokenStartsFirebase() {
        let (gate, starts) = gate()
        gate.apnsTokenArrived()
        XCTAssertTrue(gate.tokenWanted(timeout: 0.1))
        XCTAssertEqual(starts(), 1)
    }

    func testWithoutTheConfigFileNothingEverStarts() {
        let (gate, starts) = gate(hasConfig: false)
        gate.launched(permission: .allowed)
        gate.permissionAnswered(granted: true)
        XCTAssertFalse(gate.tokenWanted(timeout: 0.1))
        XCTAssertFalse(gate.started)
        XCTAssertEqual(starts(), 0)
    }

    func testTheTokenWaitsForApplesPushAddress() {
        let (gate, _) = gate()
        gate.permissionAnswered(granted: true)
        // Apple's address comes a moment after registering
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { gate.apnsTokenArrived() }
        let started = Date()
        XCTAssertTrue(gate.tokenWanted(timeout: 5))
        XCTAssertLessThan(Date().timeIntervalSince(started), 4)

        // With no address (registration failed), it gives up at its time limit
        let (failed, _) = self.gate()
        failed.permissionAnswered(granted: true)
        XCTAssertFalse(failed.tokenWanted(timeout: 0.3))
        let (told, _) = self.gate()
        told.permissionAnswered(granted: true)
        told.apnsTokenFailed()
        XCTAssertFalse(told.tokenWanted(timeout: 5))
    }
}
