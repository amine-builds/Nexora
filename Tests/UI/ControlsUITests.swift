import XCTest

/// Touches the app like a finger does and looks at what arrives at the (fake) light controller.
final class ControlsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try Fake.get("/test/reset")
        app = XCUIApplication()
        app.launch()
        openTab("Lighting")
        if !wait(6, { self.slider("Brightness").exists && self.slider("Brightness").isEnabled }) {
            enterFakeController()
        }
        try Fake.get("/test/reset")
        XCTAssertTrue(wait(6) { self.value("Brightness") == "50 percent" }, "The page should show 50 %")
    }

    // MARK: Sliders on the Lighting page

    func testFingerBesideTheThumbScrollsThePage() throws {
        let bar = slider("Brightness")
        let before = bar.frame
        let start = point(bar, 0.15)
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -220)))
        pause(1)
        XCTAssertLessThan(bar.frame.minY, before.minY - 80, "The page should scroll")
        XCTAssertEqual(value("Brightness"), "50 percent")

        let side = point(bar, 0.12)
        side.press(forDuration: 0.3, thenDragTo: side.withOffset(CGVector(dx: 100, dy: 0)))
        point(bar, 0.9).tap()
        pause(1)
        XCTAssertEqual(value("Brightness"), "50 percent", "A sideways swipe or a tap on the bar must change nothing")
        XCTAssertEqual(try Fake.commands(), [])
    }

    func testHoldingTheThumbMovesItAndThePageStaysStill() throws {
        shot("1 lighting, light on")
        let bar = slider("Brightness")
        let before = bar.frame
        let start = point(bar, 0.5)
        start.press(forDuration: 0.25, thenDragTo: start.withOffset(CGVector(dx: 90, dy: 0)))
        pause(1.5)
        let expected = 50 + Double(90 / (before.width - 26) * 100)
        XCTAssertEqual(Double(number("Brightness")), expected, accuracy: 3)
        XCTAssertEqual(bar.frame.minY, before.minY, accuracy: 2, "The page must stay still")
        let commands = try Fake.commands()
        XCTAssertEqual(commands.last, "state brightness=\(number("Brightness"))")
        XCTAssertTrue(commands.allSatisfy { $0.hasPrefix("state brightness=") }, "\(commands)")
    }

    func testMovingTheThumbAtOnceWorksToo() throws {
        let bar = slider("White temperature")
        let before = bar.frame
        let start = point(bar, 0.3)
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 120, dy: 0)))
        pause(1.5)
        XCTAssertGreaterThan(number("White temperature"), 50)
        XCTAssertEqual(bar.frame.minY, before.minY, accuracy: 2, "The page must stay still")
        XCTAssertEqual(try Fake.commands().last, "state balance=\(number("White temperature"))")
    }

    func testPageStaysStillWhenTheFingerDrifts() throws {
        let bar = slider("Brightness")
        let before = bar.frame
        let start = point(bar, 0.5)
        start.press(forDuration: 0.3, thenDragTo: start.withOffset(CGVector(dx: 60, dy: -160)))
        pause(1.5)
        XCTAssertGreaterThan(number("Brightness"), 55)
        XCTAssertEqual(bar.frame.minY, before.minY, accuracy: 2, "The page must stay still while the thumb is held")
    }

    func testTouchingTheThumbSendsNothing() throws {
        point(slider("Brightness"), 0.5).withOffset(CGVector(dx: 8, dy: 0)).press(forDuration: 0.8)
        pause(1)
        XCTAssertEqual(value("Brightness"), "50 percent", "The thumb must not jump to the finger")
        XCTAssertEqual(try Fake.commands(), [])
    }

    func testQuickSwipeOverTheThumbChangesNothing() throws {
        let bar = slider("Brightness")
        let before = bar.frame.minY
        let start = point(bar, 0.5)
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -220)), withVelocity: .fast,
                    thenHoldForDuration: 0)
        pause(1)
        print("Quick swipe that starts on the thumb: the page moved by \(Int(before - bar.frame.minY)) pt")
        XCTAssertEqual(value("Brightness"), "50 percent")
        XCTAssertEqual(try Fake.commands(), [])
    }

    func testPageFollowsTheLightAfterADrag() throws {
        let start = point(slider("Brightness"), 0.5)
        start.press(forDuration: 0.25, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 0)))
        pause(1)
        try Fake.get("/test/light?brightness=20")   // somebody turns the knob
        XCTAssertTrue(wait(6) { self.value("Brightness") == "20 percent" }, "The slider should follow the light")
    }

    func testFailedCommandPutsTheSliderBack() throws {
        try Fake.get("/test/mode?fail=1")
        let start = point(slider("Brightness"), 0.5)
        start.press(forDuration: 0.25, thenDragTo: start.withOffset(CGVector(dx: 90, dy: 0)))
        XCTAssertTrue(wait(4) { self.value("Brightness") == "50 percent" }, "The slider should go back")
        XCTAssertFalse(try Fake.commands().isEmpty)
    }

    // MARK: Bulb

    func testTheBulbSwitchesTheLight() throws {
        XCTAssertTrue(bulb.waitForExistence(timeout: 5))
        bulb.tap()
        XCTAssertTrue(wait(4) { (try? Fake.commands()) == ["state on=0"] }, sent)
        XCTAssertTrue(app.staticTexts["Light — off"].waitForExistence(timeout: 4))
        pause(0.5)
        shot("2 lighting, light off")
        bulb.tap()
        XCTAssertTrue(wait(4) { (try? Fake.commands()) == ["state on=0", "state on=1"] }, sent)
        XCTAssertTrue(app.staticTexts["Light — on"].waitForExistence(timeout: 4))
    }

    func testSwipeOverTheBulbSwitchesNothing() throws {
        XCTAssertTrue(bulb.waitForExistence(timeout: 5))
        let before = bulb.frame.minY
        let start = bulb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -200)))
        pause(1)
        XCTAssertLessThan(bulb.frame.minY, before - 80, "The page should scroll")
        XCTAssertEqual(try Fake.commands(), [])
    }

    // MARK: IR Finder

    func testIRFinderSliders() throws {
        openTab("IR Finder")
        XCTAssertTrue(wait(6) { self.slider("Speed").exists && self.slider("Speed").isEnabled })
        bringIntoView(slider("NEC start address"))
        shot("3 IR Finder sliders")

        let side = point(slider("Speed"), 0.8)
        side.press(forDuration: 0.3, thenDragTo: side.withOffset(CGVector(dx: -80, dy: 0)))
        pause(1)
        XCTAssertEqual(try Fake.commands(), [], "A swipe beside the thumb must change nothing")

        let speed = point(slider("Speed"), (300 - 80) / 920)
        speed.press(forDuration: 0.25, thenDragTo: speed.withOffset(CGVector(dx: 80, dy: 0)))
        pause(1.5)
        var commands = try Fake.commands()
        XCTAssertEqual(commands.count, 1, "\(commands)")
        XCTAssertEqual(commands.first, "ir/cmd ms=\(number("Speed"))")

        let address = point(slider("NEC start address"), 0)
        address.press(forDuration: 0.25, thenDragTo: address.withOffset(CGVector(dx: 100, dy: 0)))
        pause(1.5)
        commands = try Fake.commands()
        XCTAssertEqual(commands.count, 2, "\(commands)")
        let sent = Int(commands.last?.replacingOccurrences(of: "ir/cmd do=seek&a=", with: "") ?? "") ?? -1
        XCTAssertGreaterThan(sent, 20)
        XCTAssertEqual(value("NEC start address"), String(format: "0x%02lX", sent))

        try Fake.get("/test/mode?fail=1")
        let shown = value("Speed")
        let again = point(slider("Speed"), Double(number("Speed") - 80) / 920)
        again.press(forDuration: 0.25, thenDragTo: again.withOffset(CGVector(dx: 60, dy: 0)))
        XCTAssertTrue(wait(4) { self.value("Speed") == shown }, "After an error the slider should go back")
    }

    // MARK: Timer

    func testSleepTimer() throws {
        XCTAssertTrue(wait(12) { (try? Fake.allCommands().contains { $0.hasPrefix("timer tz=LOC") }) == true },
                      "At home the app should send the time zone by itself")
        let half = app.buttons["30 min"]
        bringIntoView(slider("Fade-out"))
        shot("4 timer card")
        half.tap()
        XCTAssertTrue(wait(4) { (try? Fake.commands()) == ["timer sleep=30&fade=5"] }, sent)
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        shot("5 sleep timer runs")
        cancel.tap()
        XCTAssertTrue(wait(4) { (try? Fake.commands().last) == "timer sleep=0" }, sent)
        XCTAssertTrue(half.waitForExistence(timeout: 4))

        app.buttons["Own time…"].tap()
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 4))
        pause(1)
        shot("6 own time")
        app.buttons["Start"].tap()
        XCTAssertTrue(wait(4) { (try? Fake.commands().last) == "timer sleep=90&fade=5" }, sent)
    }

    func testWakeUpLight() throws {
        bringIntoView(slider("Fade-in"))
        let toggle = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Wake-up light'")).firstMatch
        toggle.tap()
        XCTAssertTrue(wait(4) { (try? Fake.commands()) == ["timer wake=1&time=07:00&days=31&fade=30"] }, sent)
        app.buttons["Saturday"].tap()
        app.buttons["Sunday"].tap()
        XCTAssertTrue(wait(4) { (try? Fake.commands().last) == "timer wake=1&time=07:00&days=127&fade=30" }, sent)
        XCTAssertEqual(try Fake.commands().count, 2, "Quick changes should become one request")
        let start = point(slider("Fade-in"), 0.5)
        start.press(forDuration: 0.25, thenDragTo: start.withOffset(CGVector(dx: -80, dy: 0)))
        pause(1.5)
        XCTAssertEqual(try Fake.commands().last, "timer wake=1&time=07:00&days=127&fade=\(number("Fade-in"))")
        XCTAssertLessThan(number("Fade-in"), 25)
        shot("7 wake-up light")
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
        XCTAssertTrue(power.waitForExistence(timeout: 8))
        shot("8 remotes")
        XCTAssertTrue(app.buttons["Speed"].exists)
        XCTAssertTrue(app.buttons["Key 4"].exists, "A key without a name is called by its number")
        XCTAssertFalse(app.buttons["No code"].exists, "A key without an original code gets no button")
        power.tap()
        pause(1.5)
        XCTAssertEqual(try Fake.commands(), ["ir/send code=0x00FF02FD"])
    }

    func testChartsCanBeSwitched() throws {
        openTab("Overview")
        let humidity = app.buttons["Humidity"]
        XCTAssertTrue(humidity.waitForExistence(timeout: 5))
        bringIntoView(humidity)
        humidity.tap()
        XCTAssertTrue(app.staticTexts["Humidity history"].waitForExistence(timeout: 3))
        shot("9 overview, chart buttons")
    }

    func testTheAppComesBackAfterAPowerCut() throws {
        try Fake.get("/test/down?seconds=14")
        XCTAssertTrue(wait(14) { !self.slider("Brightness").isEnabled }, "The app should notice that nobody answers")
        XCTAssertTrue(wait(40) { self.slider("Brightness").isEnabled }, "The app should reconnect by itself")
    }

    // MARK: Helpers

    /// For messages: what arrived so far.
    private var sent: String { ((try? Fake.commands()) ?? []).description }

    private var bulb: XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Light' AND value IN {'On', 'Off', '1', '0'}")).firstMatch
    }

    private func slider(_ name: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND value != nil AND value != ''", name)).firstMatch
    }

    private func value(_ name: String) -> String { slider(name).value as? String ?? "" }

    private func number(_ name: String) -> Int { Int(value(name).prefix { $0.isNumber }) ?? -1 }

    /// A point on the slider: 0 and 1 are the thumb's middle at both ends.
    private func point(_ slider: XCUIElement, _ fraction: Double) -> XCUICoordinate {
        slider.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 13 + (slider.frame.width - 26) * fraction, dy: 22))
    }

    private func openTab(_ name: String) { app.tabBars.buttons[name].tap() }

    private func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    private func wait(_ seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if condition() { return true }
            pause(0.2)
        } while Date() < end
        return false
    }

    /// Scrolls at the left edge of the page, where nothing reacts to a finger.
    private func bringIntoView(_ element: XCUIElement) {
        let screen = app.frame
        for _ in 0..<8 where element.frame.maxY > screen.height - 140 {
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 6, dy: screen.height * 0.6))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -180)))
            pause(0.8)
        }
    }

    /// More → Light controller: the address of the fake one.
    private func enterFakeController() {
        openTab("More")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Light controller'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + "localhost:8080")
        app.buttons["Save"].tap()
        openTab("Lighting")
        XCTAssertTrue(wait(12) { self.slider("Brightness").isEnabled }, "The app should find the fake light controller")
    }

    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
