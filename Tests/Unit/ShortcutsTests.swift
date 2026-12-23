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

    func testLightOnAndSwitch() async throws {
        _ = try await LightSwitchIntent().perform()     // it was on
        _ = try await LightSwitchIntent().perform()     // now it's off
        _ = try await LightOnIntent().perform()
        XCTAssertEqual(try Fake.commands(), ["state on=0", "state on=1", "state on=1"])
    }

    func testBrightnessTurnsTheLightOnToo() async throws {
        try Fake.get("/test/light?on=0")
        let intent = LightBrightnessIntent()
        intent.percent = 40
        _ = try await intent.perform()
        XCTAssertEqual(try Fake.commands(), ["state on=1&brightness=40"])
        XCTAssertTrue(try Fake.get("/api/state").contains("\"brightness\": 40"))
    }

    /// The number comes from the light controller's own list, not from the one in the app.
    func testSceneByName() async throws {
        defer { UserDefaults.standard.removeObject(forKey: "siriScenes") }
        SavedLists.remember(scenes: ["Warm White", "Ocean", "Deep Red"])
        let found = try await LightSceneQuery().entities(matching: "red")
        XCTAssertEqual(found.map { $0.id }, ["Deep Red"])
        let intent = LightSceneIntent()
        intent.scene = found[0]
        _ = try await intent.perform()
        XCTAssertEqual(try Fake.commands(), ["state scene=2"])

        intent.scene = LightSceneEntity(id: "Gone")
        do {
            _ = try await intent.perform()
            XCTFail("This scene doesn't exist")
        } catch {
            XCTAssertEqual(Station.message(for: error), "Your light controller doesn't have this scene.")
        }
        XCTAssertEqual(try Fake.commands().count, 1)
    }

    func testRemoteKeyIsSentOnceEvenWithoutAnAnswer() async throws {
        defer { UserDefaults.standard.removeObject(forKey: "siriKeys") }
        SavedLists.remember(remotes: [
            RemoteProfile(name: "Fan", keys: [RemoteKey(name: "Power", orig: "0x00FF02FD", gen: ""),
                                              RemoteKey(name: "", orig: "0x00FF22DD", gen: ""),
                                              RemoteKey(name: "No code", orig: "", gen: "0x1")]),
            RemoteProfile(name: "", keys: [RemoteKey(name: "Mute", orig: "0x00FFC23D", gen: ""),
                                           RemoteKey(name: "Power again", orig: "0x00FF02FD", gen: "")])
        ])
        let all = try await RemoteKeyQuery().suggestedEntities()
        XCTAssertEqual(all.map { $0.name }, ["Fan Power", "Fan Key 2", "Remote 2 Mute"])
        let power = try await RemoteKeyQuery().entities(for: ["0x00FF02FD"])
        let intent = RemoteKeyIntent()
        intent.key = try XCTUnwrap(power.first)
        _ = try await intent.perform()
        XCTAssertEqual(try Fake.commands(), ["ir/send code=0x00FF02FD"])

        try Fake.get("/test/mode?mute=1")
        do {
            _ = try await intent.perform()
            XCTFail("Without an answer this should be an error")
        } catch {
            XCTAssertTrue(Station.message(for: error).contains("may have worked"), Station.message(for: error))
        }
        try await Task.sleep(nanoseconds: 2_000_000_000)
        XCTAssertEqual(try Fake.commands().count, 2)
    }

    func testSleepTimer() async throws {
        UserDefaults.standard.set(20, forKey: "sleepFadeMinutes")
        defer { UserDefaults.standard.removeObject(forKey: "sleepFadeMinutes") }
        let intent = SleepTimerIntent()
        for minutes in [45, 10, 0] {
            intent.minutes = minutes
            _ = try await intent.perform()
        }
        XCTAssertEqual(try Fake.commands(), ["timer sleep=45&fade=20", "timer sleep=10&fade=10", "timer sleep=0"])
    }

    func testSleepTimerErrorsAreReadable() async throws {
        let intent = SleepTimerIntent()
        intent.minutes = 30
        try Fake.get("/test/light?on=0")
        do {
            _ = try await intent.perform()
            XCTFail("The light is off")
        } catch {
            XCTAssertEqual(Station.message(for: error), "Turn the light on first.")
        }
        try Fake.get("/test/old")
        do {
            _ = try await intent.perform()
            XCTFail("The old sketch has no timer")
        } catch {
            XCTAssertEqual(Station.message(for: error), "Your light controller needs the new sketch for this.")
        }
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
