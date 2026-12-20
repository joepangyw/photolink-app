import XCTest
@testable import PhotoLinkGuestCore

final class DownloadBudgetTests: XCTestCase {
    let mb: Int64 = 1024 * 1024
    let t0 = Date(timeIntervalSince1970: 1_797_732_000)

    func testAPhotoStopsAt40MBAndACallAt500MB() {
        let one = DownloadBudget(started: t0)
        let photo = one.photo()
        XCTAssertNil(photo.add(40 * mb))
        XCTAssertEqual(photo.add(1), .photoTooLarge)
        XCTAssertEqual(one.worst, .photoTooLarge)

        // 12 photos of 40 MB, then 20 MB more is exactly 500 MB; one byte more is too much, for any photo
        let call = DownloadBudget(started: t0)
        for _ in 0..<12 { XCTAssertNil(call.photo().add(40 * mb)) }
        let thirteenth = call.photo()
        XCTAssertNil(thirteenth.add(20 * mb))
        XCTAssertNil(call.worst)
        XCTAssertEqual(thirteenth.add(1), .tooMuch)
        XCTAssertEqual(call.photo().add(1), .tooMuch)
        XCTAssertEqual(call.worst, .tooMuch)
        XCTAssertTrue(call.stopped(now: t0))
    }

    func testAPhotoHas60SecondsAndACall5Minutes() {
        let budget = DownloadBudget(started: t0)
        // A photo's own minute, from its start to its end (not between reads)
        XCTAssertEqual(budget.timeLeft(photoStarted: t0, now: t0.addingTimeInterval(10)), 50, accuracy: 0.001)
        // Near the end of the call, the call's 5 minutes are what's left
        XCTAssertEqual(budget.timeLeft(photoStarted: t0.addingTimeInterval(250), now: t0.addingTimeInterval(260)), 40, accuracy: 0.001)
        XCTAssertEqual(budget.callTimeLeft(now: t0.addingTimeInterval(120)), 180, accuracy: 0.001)
        XCTAssertFalse(budget.stopped(now: t0.addingTimeInterval(299)))
        XCTAssertTrue(budget.stopped(now: t0.addingTimeInterval(300)))
        XCTAssertLessThanOrEqual(budget.timeLeft(photoStarted: t0.addingTimeInterval(299), now: t0.addingTimeInterval(301)), 0)
    }

    func testWhatALimitSays() {
        let none = DownloadBudget(started: t0)
        XCTAssertEqual(none.failureMessage(saved: 2, total: 3), "Saved 2 of 3 photos. Try again for the rest.")
        let slow = DownloadBudget(started: t0)
        slow.note(.tooSlow)
        XCTAssertEqual(slow.failureMessage(saved: 1, total: 4), "Saved 1 of 4 photos. Try again for the rest.")
        slow.note(.photoTooLarge)
        XCTAssertEqual(slow.failureMessage(saved: 1, total: 4), "A photo was too large to save.")
        slow.note(.tooMuch)
        slow.note(.tooSlow)
        XCTAssertEqual(slow.worst, .tooMuch)
        XCTAssertEqual(slow.failureMessage(saved: 1, total: 4), "Too many photos at once.")
    }
}
