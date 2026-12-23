import XCTest
@testable import Nexora

final class HistoryTests: XCTestCase {
    private func point(_ minute: Int, _ indoor: Double?, _ outdoor: Double?) -> HistoryStore.Point {
        HistoryStore.Point(id: minute, date: Date(timeIntervalSince1970: Double(minute) * 60), indoor: indoor, outdoor: outdoor)
    }

    /// The outdoor probe is silent for 50 minutes while the indoor one goes on.
    func testAnOutageBreaksOnlyItsOwnLine() {
        let points = [point(0, 20, 10), point(10, 21, 11), point(20, 21, nil), point(30, 22, nil), point(40, 22, nil),
                      point(50, 22, nil), point(60, 23, 12), point(70, 23, 13)]
        let inside = HistoryStore.line("Inside", points, \.indoor, gap: 30 * 60)
        let outside = HistoryStore.line("Outside", points, \.outdoor, gap: 30 * 60)
        XCTAssertEqual(Set(inside.map { $0.run }).count, 1)
        XCTAssertEqual(inside.count, 8)
        XCTAssertEqual(outside.map { $0.run }, ["Outside 0", "Outside 0", "Outside 1", "Outside 1"])
        XCTAssertFalse(outside.contains { $0.alone })
    }

    func testASinglePointBetweenOutagesStaysVisible() {
        let dots = HistoryStore.line("Inside", [point(0, 20, nil), point(100, 21, nil), point(200, 22, nil), point(210, 22, nil)],
                                     \.indoor, gap: 30 * 60)
        XCTAssertEqual(dots.map { $0.alone }, [true, true, false, false])
    }

    func testOnlyTemperaturesGoBelowZero() {
        XCTAssertEqual(HistoryMetric.temperature.domain([-3, 2]).lowerBound, -4)
        XCTAssertEqual(HistoryMetric.tvoc.domain([0, 40]).lowerBound, 0)
        XCTAssertEqual(HistoryMetric.humidity.domain([1, 60]).lowerBound, 0)
        XCTAssertEqual(HistoryMetric.pressure.domain([1010, 1015]), 1009...1016)
        XCTAssertEqual(HistoryMetric.pressure.text(1013.25), "1013.2 hPa")
        XCTAssertEqual(HistoryMetric.eco2.text(nil), "—")
    }

    /// Points saved by 1.4.1 have no humidity and no version: they must still load.
    func testOldSavedPointsStillLoad() throws {
        let old = #"{"id":7,"date":700000000,"indoor":20.5,"outdoor":11.2,"bme":21}"#
        let point = try JSONDecoder().decode(HistoryStore.Point.self, from: Data(old.utf8))
        XCTAssertEqual(point.indoor, 20.5)
        XCTAssertNil(point.humidity)
    }

    /// Older firmware sends no "fade", the new one only while a fade runs.
    func testLightStateWithAndWithoutFade() throws {
        let start = #"{"on":true,"label":"Wake-up","sceneIndex":-1,"balance":0,"brightness":100,"r":0,"g":0,"b":0,"type":0,"leds":true"#
        let plain = try JSONDecoder().decode(LightState.self, from: Data((start + "}").utf8))
        XCTAssertEqual(plain.shownBrightness, 100)
        let fading = try JSONDecoder().decode(LightState.self, from: Data((start + #","fade":{"kind":"wake","level":7}}"#).utf8))
        XCTAssertEqual(fading.shownBrightness, 7)
    }
}
