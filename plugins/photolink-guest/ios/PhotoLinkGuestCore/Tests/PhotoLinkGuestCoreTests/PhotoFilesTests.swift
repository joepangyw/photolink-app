import XCTest
@testable import PhotoLinkGuestCore

final class PhotoFilesTests: XCTestCase {
    let singapore = TimeZone(identifier: "Asia/Singapore")!

    func testOnlyHttpsAddressesAreFetchedAtMost50() throws {
        // Where the download page's photos are: PhotoLink's storage, the older Firebase copies, the
        // site itself, and Google Drive (photos with no frame)
        XCTAssertTrue(PhotoFiles.allowed("https://media.creativemedia.sg/d/acme/AbC123/0.jpg"))
        XCTAssertTrue(PhotoFiles.allowed("https://photolink.creativemedia.sg/samples/1.jpg"))
        XCTAssertTrue(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.app/o/a%2Fb.jpg?alt=media"))
        XCTAssertTrue(PhotoFiles.allowed("https://drive.google.com/uc?export=download&id=abc"))
        XCTAssertTrue(PhotoFiles.allowed("https://drive.usercontent.google.com/download?id=abc&export=download"))
        XCTAssertTrue(PhotoFiles.allowed("HTTPS://Media.CreativeMedia.sg/d/acme/x/1.jpg"))

        // Anything else is refused
        XCTAssertFalse(PhotoFiles.allowed("http://media.creativemedia.sg/d/acme/x/0.jpg"))
        XCTAssertFalse(PhotoFiles.allowed("https://example.com/photo.jpg"))
        XCTAssertFalse(PhotoFiles.allowed("https://media.creativemedia.sg.example.com/0.jpg"))
        XCTAssertFalse(PhotoFiles.allowed("https://evil.media.creativemedia.sg/0.jpg"))
        XCTAssertFalse(PhotoFiles.allowed("https://someone@media.creativemedia.sg/0.jpg"))
        XCTAssertFalse(PhotoFiles.allowed("https://media.creativemedia.sg:8443/0.jpg"))
        XCTAssertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/another-bucket/o/a.jpg?alt=media"))
        XCTAssertFalse(PhotoFiles.allowed("https://drive.google.com/file/d/abc/view"))
        // The Firebase bucket is a whole path segment, Drive's download is /uc exactly
        XCTAssertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.app.evil/o/a.jpg"))
        XCTAssertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.appx/o/a.jpg"))
        XCTAssertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.app/o/%2e%2e/x"))
        XCTAssertFalse(PhotoFiles.allowed("https://drive.google.com/ucx"))
        XCTAssertFalse(PhotoFiles.allowed("https://drive.google.com/uc/x"))
        XCTAssertFalse(PhotoFiles.allowed("https://usercontent.google.com/download?id=abc"))
        XCTAssertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.app/../another-bucket/o/a.jpg"))
        XCTAssertFalse(PhotoFiles.allowed("file:///etc/hosts"))
        XCTAssertFalse(PhotoFiles.allowed("data:image/jpeg;base64,AAAA"))
        XCTAssertFalse(PhotoFiles.allowed(""))

        // A call takes at most 50, every one allowed
        let photo = "https://media.creativemedia.sg/d/acme/x/0.jpg"
        XCTAssertEqual(try PhotoFiles.checked([]).count, 0)
        XCTAssertEqual(try PhotoFiles.checked(Array(repeating: photo, count: 50)).count, 50)
        XCTAssertThrowsError(try PhotoFiles.checked(Array(repeating: photo, count: 51))) { error in
            XCTAssertEqual((error as? PhotoFiles.Refused)?.message, "Choose up to 50 photos at a time.")
        }
        XCTAssertThrowsError(try PhotoFiles.checked([photo, "https://example.com/photo.jpg"])) { error in
            XCTAssertEqual((error as? PhotoFiles.Refused)?.message, "These photos can't be saved from here.")
        }
    }

    func testSavedPhotosAreNamedPhotoLinkDateNumber() {
        // 20 Dec 2026, 10:00 in Singapore
        let morning = Date(timeIntervalSince1970: 1_797_732_000)
        XCTAssertEqual(PhotoFiles.fileName(index: 0, count: 5, date: morning, timeZone: singapore), "PhotoLink-20261220-01.jpg")
        XCTAssertEqual(PhotoFiles.fileName(index: 9, count: 12, date: morning, timeZone: singapore), "PhotoLink-20261220-10.jpg")
        XCTAssertEqual(PhotoFiles.fileName(index: 49, count: 50, date: morning, timeZone: singapore), "PhotoLink-20261220-50.jpg")
        // The phone's own date: 17:00 UTC on the 20th is already the 21st in Singapore
        let lateUtc = Date(timeIntervalSince1970: 1_797_786_000)
        XCTAssertEqual(PhotoFiles.fileName(index: 0, count: 1, date: lateUtc, timeZone: singapore), "PhotoLink-20261221-01.jpg")
        XCTAssertEqual(PhotoFiles.fileName(index: 0, count: 1, date: lateUtc, timeZone: TimeZone(identifier: "UTC")!), "PhotoLink-20261220-01.jpg")
    }

    func testAFailedSaveSaysHowManyWereSaved() {
        XCTAssertEqual(PhotoFiles.saveFailure(saved: 3, total: 5), "Saved 3 of 5 photos. Try again for the rest.")
        XCTAssertEqual(PhotoFiles.saveFailure(saved: 1, total: 2), "Saved 1 of 2 photos. Try again for the rest.")
        XCTAssertEqual(PhotoFiles.saveFailure(saved: 0, total: 4), "Couldn't save the photos. Check you're online and try again.")
        XCTAssertEqual(PhotoFiles.saveFailure(saved: 0, total: 1), "Couldn't save the photo. Check you're online and try again.")
        XCTAssertEqual(PhotoFiles.photosDenied, "Photos access is off. Turn it on in Settings → PhotoLink.")
    }
}
