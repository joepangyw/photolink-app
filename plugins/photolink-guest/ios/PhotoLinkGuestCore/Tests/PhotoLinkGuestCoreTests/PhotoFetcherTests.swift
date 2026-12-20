import XCTest
@testable import PhotoLinkGuestCore

/// Serves made-up answers to the fetcher's session, so its limits and redirect check run without a network
final class StubProtocol: URLProtocol {
    enum Route {
        case body(Data, chunk: Int)
        case redirect(to: String)
        case stall
    }

    private static let lock = NSLock()
    private static var routes: [String: Route] = [:]
    private static var seen: [String] = []

    static func reset(_ newRoutes: [String: Route]) {
        lock.lock(); defer { lock.unlock() }
        routes = newRoutes
        seen = []
    }

    static var requested: [String] {
        lock.lock(); defer { lock.unlock() }
        return seen
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        StubProtocol.lock.lock()
        StubProtocol.seen.append(url.absoluteString)
        let route = StubProtocol.routes[url.absoluteString]
        StubProtocol.lock.unlock()
        switch route {
        case .body(let data, let chunk):
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "image/jpeg"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            var start = 0
            while start < data.count {
                let end = min(start + chunk, data.count)
                client?.urlProtocol(self, didLoad: data.subdata(in: start..<end))
                start = end
            }
            client?.urlProtocolDidFinishLoading(self)
        case .redirect(let to):
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": to])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: to)!), redirectResponse: response)
        case .stall:
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "image/jpeg"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(repeating: 1, count: 10))
        case nil:
            let response = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

final class PhotoFetcherTests: XCTestCase {
    let photo = URL(string: "https://media.creativemedia.sg/d/acme/x/0.jpg")!
    let other = URL(string: "https://media.creativemedia.sg/d/acme/x/1.jpg")!
    var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("PhotoFetcherTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Small limits, so the tests are quick
    func fetcher(maxPhotoBytes: Int64 = 4096, maxCallBytes: Int64 = 1 << 20, photoSeconds: TimeInterval = 2) -> (PhotoFetcher, DownloadBudget) {
        let budget = DownloadBudget(limits: .init(maxPhotoBytes: maxPhotoBytes, maxCallBytes: maxCallBytes, maxPhotoSeconds: photoSeconds, maxCallSeconds: 30))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return (PhotoFetcher(budget: budget, configuration: configuration), budget)
    }

    func testAPhotoWithinItsCapIsKept() async throws {
        StubProtocol.reset([photo.absoluteString: .body(Data(repeating: 7, count: 3000), chunk: 1000)])
        let (fetcher, budget) = fetcher()
        defer { fetcher.finish() }
        let file = await fetcher.fetch(photo, to: folder.appendingPathComponent("a.jpg"))
        XCTAssertEqual(file?.lastPathComponent, "a.jpg")
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(file)).count, 3000)
        XCTAssertNil(budget.worst)
    }

    func testADownloadOverItsCapStopsAndLeavesNoFile() async {
        StubProtocol.reset([photo.absoluteString: .body(Data(repeating: 7, count: 10_000), chunk: 1000)])
        let (fetcher, budget) = fetcher()
        defer { fetcher.finish() }
        let target = folder.appendingPathComponent("big.jpg")
        let file = await fetcher.fetch(photo, to: target)
        XCTAssertNil(file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertEqual(budget.worst, .photoTooLarge)
    }

    func testACallOverItsCapStopsTheRest() async {
        StubProtocol.reset([
            photo.absoluteString: .body(Data(repeating: 7, count: 3000), chunk: 1000),
            other.absoluteString: .body(Data(repeating: 7, count: 3000), chunk: 1000),
        ])
        let (fetcher, budget) = fetcher(maxCallBytes: 5000)
        defer { fetcher.finish() }
        let first = await fetcher.fetch(photo, to: folder.appendingPathComponent("1.jpg"))
        XCTAssertNotNil(first)
        let second = await fetcher.fetch(other, to: folder.appendingPathComponent("2.jpg"))
        XCTAssertNil(second)
        XCTAssertEqual(budget.worst, .tooMuch)
        // Nothing more is fetched once the call is over its cap
        let third = await fetcher.fetch(photo, to: folder.appendingPathComponent("3.jpg"))
        XCTAssertNil(third)
        XCTAssertEqual(StubProtocol.requested.count, 2)
    }

    func testARedirectOffPhotoLinksHostsIsRefused() async {
        StubProtocol.reset([
            photo.absoluteString: .redirect(to: "https://example.com/photo.jpg"),
            "https://example.com/photo.jpg": .body(Data(repeating: 7, count: 100), chunk: 100),
        ])
        let (fetcher, _) = fetcher()
        defer { fetcher.finish() }
        let file = await fetcher.fetch(photo, to: folder.appendingPathComponent("r.jpg"))
        XCTAssertNil(file)
        XCTAssertEqual(fetcher.redirectsChecked, 1)
        XCTAssertFalse(StubProtocol.requested.contains("https://example.com/photo.jpg"))
    }

    func testARedirectToAPhotoLinkHostIsFollowed() async {
        let drive = "https://drive.google.com/uc?export=download&id=abc"
        let content = "https://drive.usercontent.google.com/download?id=abc&export=download"
        StubProtocol.reset([
            drive: .redirect(to: content),
            content: .body(Data(repeating: 7, count: 100), chunk: 100),
        ])
        let (fetcher, _) = fetcher()
        defer { fetcher.finish() }
        let file = await fetcher.fetch(URL(string: drive)!, to: folder.appendingPathComponent("d.jpg"))
        XCTAssertNotNil(file)
        XCTAssertEqual(fetcher.redirectsChecked, 1)
    }

    func testAStalledDownloadStopsAtItsTimeLimit() async {
        StubProtocol.reset([photo.absoluteString: .stall])
        let (fetcher, budget) = fetcher(photoSeconds: 0.5)
        defer { fetcher.finish() }
        let started = Date()
        let target = folder.appendingPathComponent("slow.jpg")
        let file = await fetcher.fetch(photo, to: target)
        XCTAssertNil(file)
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertEqual(budget.worst, .tooSlow)
    }
}
