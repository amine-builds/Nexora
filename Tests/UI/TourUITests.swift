import XCTest

/// Opens every page and small window and takes pictures, for a look at the design.
final class TourUITests: NexoraUITestCase {
    func testEveryPage() {
        for (tab, screens) in [("Overview", 3), ("Lighting", 4), ("IR Finder", 4), ("Remotes", 3), ("More", 2)] {
            openTab(tab)
            pause(2)
            for screen in 1...screens {
                shot("\(tab) \(screen)")
                let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 6, dy: app.frame.height * 0.8))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -560)))
                pause(1.2)
            }
        }
    }

    func testEveryWindow() {
        openTab("IR Finder")
        let map = app.buttons["Map"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 20))
        bringIntoView(map)
        map.tap()
        pictureAndCancel("Window Map")

        openTab("More")
        for name in ["Light controller", "Away access", "Widget"] {
            row(name).tap()
            pictureAndCancel("Window " + name)
        }
        row("Live log").tap()
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 20))
        pause(2)
        shot("Window Live log")
    }

    private func row(_ name: String) -> XCUIElement {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), name)
        return row
    }

    private func pictureAndCancel(_ name: String) {
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 20), name)
        pause(1.5)
        shot(name)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 20), name)
    }
}
