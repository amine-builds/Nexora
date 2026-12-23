import XCTest

/// Touches the app like a finger does and looks at what arrives at the (fake) light controller.
class NexoraUITestCase: XCTestCase {
    var app: XCUIApplication!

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
        XCTAssertTrue(wait(20) { self.value("Brightness") == "50 percent" }, "The page should show 50 %")
    }

    // MARK: Helpers

    /// For messages: what arrived so far.
    var sent: String { ((try? Fake.commands()) ?? []).description }

    var bulb: XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Light' AND value IN {'On', 'Off', '1', '0'}")).firstMatch
    }

    func slider(_ name: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND value != nil AND value != ''", name)).firstMatch
    }

    func value(_ name: String) -> String { slider(name).value as? String ?? "" }

    func number(_ name: String) -> Int { Int(value(name).prefix { $0.isNumber }) ?? -1 }

    /// A point on the slider: 0 and 1 are the thumb's middle at both ends.
    func point(_ slider: XCUIElement, _ fraction: Double) -> XCUICoordinate {
        slider.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 13 + (slider.frame.width - 26) * fraction, dy: 22))
    }

    /// Slow machines need a while to open the app.
    func openTab(_ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: 60), "The app should open")
        tab.tap()
    }

    func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    func wait(_ seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if condition() { return true }
            pause(0.2)
        } while Date() < end
        return false
    }

    /// Scrolls at the left edge of the page, where nothing reacts to a finger.
    func bringIntoView(_ element: XCUIElement) {
        let screen = app.frame
        for _ in 0..<20 where element.frame.maxY > screen.height - 140 {
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 6, dy: screen.height * 0.6))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -180)))
            pause(0.8)
        }
    }

    /// More → Light controller: the address of the fake one.
    func enterFakeController() {
        openTab("More")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Light controller'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        // The very first keyboard takes a while on a slow machine, and a tap can get lost meanwhile.
        for _ in 0..<12 where !hasKeyboard(field) {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
            _ = wait(8) { self.hasKeyboard(field) }
        }
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + "localhost:8080")
        app.buttons["Save"].tap()
        openTab("Lighting")
        XCTAssertTrue(wait(40) { self.slider("Brightness").isEnabled }, "The app should find the fake light controller")
    }

    private func hasKeyboard(_ field: XCUIElement) -> Bool {
        (field.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    /// The Mac takes the picture, not the test: on a slow machine that can fail, and it says nothing about the app.
    func shot(_ name: String) {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "picture"
        _ = try? Fake.get("/test/shot?name=" + encoded, timeout: 60)
    }
}
