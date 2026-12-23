import XCTest

/// Sliders and bulb.
final class ControlsUITests: NexoraUITestCase {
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
        XCTAssertTrue(wait(20) { self.value("Brightness") == "20 percent" }, "The slider should follow the light")
    }

    func testFailedCommandPutsTheSliderBack() throws {
        try Fake.get("/test/mode?fail=1")
        let start = point(slider("Brightness"), 0.5)
        start.press(forDuration: 0.25, thenDragTo: start.withOffset(CGVector(dx: 90, dy: 0)))
        XCTAssertTrue(wait(20) { self.value("Brightness") == "50 percent" }, "The slider should go back")
        XCTAssertFalse(try Fake.commands().isEmpty)
    }

    // MARK: Bulb

    func testTheBulbSwitchesTheLight() throws {
        XCTAssertTrue(bulb.waitForExistence(timeout: 20))
        bulb.tap()
        XCTAssertTrue(wait(20) { (try? Fake.commands()) == ["state on=0"] }, sent)
        XCTAssertTrue(app.staticTexts["Light — off"].waitForExistence(timeout: 20))
        pause(0.5)
        shot("2 lighting, light off")
        bulb.tap()
        XCTAssertTrue(wait(20) { (try? Fake.commands()) == ["state on=0", "state on=1"] }, sent)
        XCTAssertTrue(app.staticTexts["Light — on"].waitForExistence(timeout: 20))
    }

    func testSwipeOverTheBulbSwitchesNothing() throws {
        XCTAssertTrue(bulb.waitForExistence(timeout: 20))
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
        XCTAssertTrue(wait(20) { self.slider("Speed").exists && self.slider("Speed").isEnabled })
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
        XCTAssertTrue(wait(20) { self.value("Speed") == shown }, "After an error the slider should go back")
    }
}
