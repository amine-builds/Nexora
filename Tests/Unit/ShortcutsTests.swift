import AppIntents
import XCTest
@testable import Nexora

/// The Siri action against the fake light controller.
@MainActor
final class ShortcutsTests: XCTestCase {
    private func use(_ host: String) {
        var settings = ConnectionSettings()
        settings.controllerHost = host
        XCTAssertTrue(SettingsStore().save(settings))
    }

    override func setUp() async throws {
        use("localhost:8080")
        try await untilTheMachineIsReady()
        try Fake.get("/test/reset")
    }

    /// Right after the simulator's start even an answer from the same machine can take longer than the 2.5 s
    /// the Siri action waits for the light at home.
    private func untilTheMachineIsReady() async throws {
        for _ in 0..<40 {
            let start = Date()
            let reply = try? await LocalHTTP().send(host: "localhost:8080", method: "GET", path: "/api/state", form: nil, timeout: 10)
            if reply?.status == 200, Date().timeIntervalSince(start) < 0.5 { return }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        XCTFail("The fake light controller answers too slowly")
    }

    func testLightOffIsSentExactlyOnce() async throws {
        _ = try await LightOffIntent().perform()
        XCTAssertEqual(try Fake.commands(), ["state on=0"])
    }

    /// The command arrives, but the answer gets lost: it must not be sent again.
    func testLostAnswerIsNotRepeated() async throws {
        try Fake.get("/test/mode?mute=1")
        do {
            _ = try await LightOffIntent().perform()
            XCTFail("Without an answer this should be an error")
        } catch {
            XCTAssertTrue(Station.message(for: error).contains("may have worked"), Station.message(for: error))
        }
        try await Task.sleep(nanoseconds: 2_000_000_000)
        XCTAssertEqual(try Fake.commands(), ["state on=0"])
    }

    func testAnErrorIsReadable() async throws {
        try Fake.get("/test/mode?fail=1")
        do {
            _ = try await LightOffIntent().perform()
            XCTFail("Error 500 should be an error")
        } catch {
            XCTAssertEqual(Station.message(for: error), "The light controller answered with error 500.")
        }
    }

    func testNothingIsSentWithoutAConnection() async throws {
        use("localhost:9")
        do {
            _ = try await LightOffIntent().perform()
            XCTFail("Nobody answers there")
        } catch {
            XCTAssertEqual(Station.message(for: error), "Not connected to your light controller.")
        }
        XCTAssertEqual(try Fake.commands(), [])
        use("localhost:8080")
    }
}
