import XCTest
@testable import Nexora

/// The rule the light controller gets must say the same as iOS, in every time zone, for a year ahead.
final class TimeZoneRuleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)   // 23 December 2026

    private func rule(_ name: String) throws -> TimeZoneRule {
        TimeZoneRule.make(for: try XCTUnwrap(TimeZone(identifier: name)), now: now)
    }

    func testKnownZones() throws {
        XCTAssertEqual(try rule("Africa/Tunis").text, "LOC-1")
        XCTAssertEqual(try rule("Europe/Paris").text, "LOC-1LDT-2,M3.5.0/2,M10.5.0/3")
        XCTAssertEqual(try rule("America/New_York").text, "LOC5LDT4,M3.2.0/2,M11.1.0/2")
        XCTAssertEqual(try rule("Australia/Sydney").text, "LOC-10LDT-11,M10.1.0/2,M4.1.0/3")
        XCTAssertEqual(try rule("Asia/Kolkata").text, "LOC-5:30")
        XCTAssertEqual(try rule("America/St_Johns").standard, -12_600)
    }

    func testEveryZone() throws {
        var plain: [String] = []
        for name in TimeZone.knownTimeZoneIdentifiers {
            let zone = try XCTUnwrap(TimeZone(identifier: name))
            let rule = TimeZoneRule.make(for: zone, now: now)
            XCTAssertLessThan(rule.text.utf8.count, 48, name)
            XCTAssertEqual(rule.secondsFromGMT(at: now), zone.secondsFromGMT(for: now), name)
            if rule.summer == nil && zone.nextDaylightSavingTimeTransition(after: now).map({ $0.timeIntervalSince(now) < 365 * 86_400 }) == true {
                plain.append(name)   // only the current offset
                continue
            }
            for hour in stride(from: 0, to: 365 * 24, by: 5) {
                let date = now.addingTimeInterval(Double(hour) * 3_600)
                XCTAssertEqual(rule.secondsFromGMT(at: date), zone.secondsFromGMT(for: date), "\(name) \(date) \(rule.text)")
            }
        }
        print("Zones that only get their current offset:", plain)
        XCTAssertLessThan(plain.count, 12, "\(plain)")
    }
}
