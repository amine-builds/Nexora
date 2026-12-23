import XCTest
@testable import Nexora

/// The Overview is left while it still loads: the download is finished, and nothing counts as an error.
@MainActor
final class DownloadTests: XCTestCase {
    /// Answers in place of ThingSpeak and Adafruit IO, after half a second.
    final class SlowServer: URLProtocol {
        static let now = ISO8601DateFormatter().string(from: Date())

        override class func canInit(with request: URLRequest) -> Bool {
            ["api.thingspeak.com", "io.adafruit.com"].contains(request.url?.host ?? "")
        }

        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            Thread.sleep(forTimeInterval: 0.5)
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
            let body: String
            if url.host == "api.thingspeak.com" {
                body = "{\"feeds\":[{\"created_at\":\"\(SlowServer.now)\",\"entry_id\":7,\"field1\":\"21\",\"field2\":\"48\"}]}"
            } else if url.path.contains("/groups/") {
                body = "{\"feeds\":[{\"key\":\"room-temperature.humidity\"}]}"
            } else {
                body = "{\"value\":\"48\",\"created_at\":\"\(SlowServer.now)\"}"
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    private var settings: ConnectionSettings {
        var all = ConnectionSettings()
        all.thingSpeakChannel = "1"
        all.thingSpeakKey = "test"
        all.adafruitUser = "test"
        all.adafruitKey = "test"
        return all
    }

    override func setUp() async throws {
        URLProtocol.registerClass(SlowServer.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(SlowServer.self)
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("thingspeak-history.json"))
    }

    func testHistory() async throws {
        let settings = self.settings
        let store = HistoryStore()
        let page = Task { await store.refresh(settings: settings, force: true) }
        try await Task.sleep(nanoseconds: 200_000_000)
        page.cancel()
        await page.value
        XCTAssertNil(store.problem)
        XCTAssertEqual(store.points.last?.humidity, 48)
    }

    func testAdafruit() async throws {
        let settings = self.settings
        let store = AdafruitStore()
        let page = Task { await store.refresh(settings: settings, force: true) }
        try await Task.sleep(nanoseconds: 200_000_000)
        page.cancel()
        await page.value
        XCTAssertNil(store.problem)
        XCTAssertEqual(store.readings[.humidity]?.value, 48)
    }
}
