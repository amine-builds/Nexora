import XCTest

/// Timer, fan buttons, charts and the connection.
final class PagesUITests: NexoraUITestCase {
    // MARK: Timer

    func testSleepTimer() throws {
        XCTAssertTrue(wait(12) { (try? Fake.allCommands().contains { $0.hasPrefix("timer tz=LOC") }) == true },
                      "At home the app should send the time zone by itself")
        let half = app.buttons["30 min"]
        bringIntoView(slider("Fade-out"))
        shot("4 timer card")
        half.tap()
        XCTAssertTrue(wait(20) { (try? Fake.commands()) == ["timer sleep=30&fade=5"] }, sent)
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 20))
        shot("5 sleep timer runs")
        cancel.tap()
        XCTAssertTrue(wait(20) { (try? Fake.commands().last) == "timer sleep=0" }, sent)
        XCTAssertTrue(half.waitForExistence(timeout: 20))

        app.buttons["Own time…"].tap()
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 20))
        pause(1)
        shot("6 own time")
        app.buttons["Start"].tap()
        XCTAssertTrue(wait(20) { (try? Fake.commands().last) == "timer sleep=90&fade=5" }, sent)
    }

    func testWakeUpLight() throws {
        bringIntoView(slider("Fade-in"))
        let toggle = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Wake-up light'")).firstMatch
        toggle.tap()
        XCTAssertTrue(wait(20) { (try? Fake.commands()) == ["timer wake=1&time=07:00&days=31&fade=30"] }, sent)
        let start = Date()
        app.buttons["Saturday"].tap()
        app.buttons["Sunday"].tap()
        let together = Date().timeIntervalSince(start) < 1   // slow machines need longer, then two requests are right
        XCTAssertTrue(wait(20) { (try? Fake.commands().last) == "timer wake=1&time=07:00&days=127&fade=30" }, sent)
        XCTAssertLessThanOrEqual(try Fake.commands().count, together ? 2 : 3, "Quick changes should become one request")
        print("Two quick changes became one request:", try Fake.commands().count == 2, "| taps within a second:", together)
        let thumb = point(slider("Fade-in"), 0.5)
        thumb.press(forDuration: 0.25, thenDragTo: thumb.withOffset(CGVector(dx: -80, dy: 0)))
        pause(1.5)
        XCTAssertEqual(try Fake.commands().last, "timer wake=1&time=07:00&days=127&fade=\(number("Fade-in"))")
        XCTAssertLessThan(number("Fade-in"), 25)
        shot("7 wake-up light")
    }

    /// The second change comes while the first one is still on its way: the app calls off its own request.
    func testQuickChangesShowNoError() throws {
        bringIntoView(slider("Fade-in"))
        try Fake.get("/test/mode?slow=4")
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Wake-up light'")).firstMatch.tap()
        XCTAssertTrue(wait(20) { (try? Fake.commands().count) == 1 }, sent)
        app.buttons["Saturday"].tap()
        XCTAssertFalse(app.staticTexts["Couldn't reach the light controller."].waitForExistence(timeout: 3))
        XCTAssertTrue(wait(20) { (try? Fake.commands().last) == "timer wake=1&time=07:00&days=63&fade=30" }, sent)
    }

    func testOldSketchWithoutTimer() throws {
        try Fake.get("/test/old")
        app.terminate()
        app.launch()
        openTab("Lighting")
        let hint = app.staticTexts["Your light controller needs the new sketch for this"]
        XCTAssertTrue(hint.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["30 min"].exists)
    }

    // MARK: Fan buttons, charts, connection

    func testFanButtonsSendTheKeyOnce() throws {
        openTab("Remotes")
        let power = app.buttons["Power"]
        XCTAssertTrue(power.waitForExistence(timeout: 20))
        shot("8 remotes")
        XCTAssertTrue(app.buttons["Speed"].exists)
        XCTAssertTrue(app.buttons["Key 4"].exists, "A key without a name is called by its number")
        XCTAssertFalse(app.buttons["No code"].exists, "A key without an original code gets no button")
        power.tap()
        pause(1.5)
        XCTAssertEqual(try Fake.commands(), ["ir/send code=0x00FF02FD"])
    }

    /// The key arrives, but the answer gets lost. A second time could switch the fan off again.
    func testAKeyWithoutAnAnswerIsNotSentAgain() throws {
        openTab("Remotes")
        let power = app.buttons["Power"]
        XCTAssertTrue(power.waitForExistence(timeout: 20))
        try Fake.get("/test/mode?mute=1&slow=3")   // the message is there for 3 s only, so it shouldn't come at once
        power.tap()
        XCTAssertTrue(app.staticTexts["No answer. The key may have been sent anyway."].waitForExistence(timeout: 20))
        pause(2)
        XCTAssertEqual(try Fake.commands(), ["ir/send code=0x00FF02FD"])
    }

    func testChartsCanBeSwitched() throws {
        openTab("Overview")
        let humidity = app.buttons["Humidity"]
        XCTAssertTrue(humidity.waitForExistence(timeout: 20))
        bringIntoView(humidity)
        humidity.tap()
        XCTAssertTrue(app.staticTexts["Humidity history"].waitForExistence(timeout: 20))
        shot("9 overview, chart buttons")
    }

    func testTheAppComesBackAfterAPowerCut() throws {
        try Fake.get("/test/down?seconds=14")
        XCTAssertTrue(wait(14) { !self.slider("Brightness").isEnabled }, "The app should notice that nobody answers")
        XCTAssertTrue(wait(40) { self.slider("Brightness").isEnabled }, "The app should reconnect by itself")
    }
}
