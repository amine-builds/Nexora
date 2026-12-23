import Foundation

/// The iPhone's time zone as a rule the light controller understands: "LOC-1" for UTC+1, or with summer time
/// "LOC-1LDT-2,M3.5.0/2,M10.5.0/3" (last Sunday in March at 2:00, last Sunday in October at 3:00).
/// The light needs it for the wake-up, because it only gets world time from the internet.
struct TimeZoneRule: Equatable {
    /// "Second Sunday in March at 2:00", in the local time before the clocks change.
    struct Change: Equatable {
        var month: Int
        /// 1 to 4, or 5 for the last one of the month.
        var week: Int
        /// 0 = Sunday.
        var weekday: Int
        /// Seconds after midnight.
        var time: Int

        var text: String { "M\(month).\(week).\(weekday)/" + TimeZoneRule.clock(time) }

        /// The moment in the given year, as if the clock showed UTC.
        func moment(in year: Int) -> TimeInterval {
            let first = TimeZoneRule.utc.date(from: DateComponents(year: year, month: month, day: 1)) ?? .distantPast
            let days = TimeZoneRule.utc.range(of: .day, in: .month, for: first)?.count ?? 30
            let firstWeekday = TimeZoneRule.utc.component(.weekday, from: first) - 1
            var day = 1 + (weekday - firstWeekday + 7) % 7 + (week - 1) * 7
            while day > days {
                day -= 7
            }
            return first.timeIntervalSince1970 + Double((day - 1) * 86_400 + time)
        }
    }

    /// Seconds from UTC.
    var standard: Int
    var summer: Int?
    var start: Change?
    var end: Change?

    var text: String {
        guard let summer, let start, let end else { return "LOC" + TimeZoneRule.offset(standard) }
        return "LOC" + TimeZoneRule.offset(standard) + "LDT" + TimeZoneRule.offset(summer) + "," + start.text + "," + end.text
    }

    /// What the light controller will use at that moment.
    func secondsFromGMT(at date: Date) -> Int {
        guard let summer, let start, let end else { return standard }
        let year = TimeZoneRule.utc.component(.year, from: date.addingTimeInterval(Double(standard)))
        let now = date.timeIntervalSince1970
        let on = start.moment(in: year) - Double(standard)
        let off = end.moment(in: year) - Double(summer)
        let isSummer = on < off ? (now >= on && now < off) : (now >= on || now < off)
        return isSummer ? summer : standard
    }

    // MARK: Building it from what iOS knows

    static func make(for zone: TimeZone = .current, now: Date = Date()) -> TimeZoneRule {
        let plain = TimeZoneRule(standard: zone.secondsFromGMT(for: now))
        guard let first = zone.nextDaylightSavingTimeTransition(after: now), first.timeIntervalSince(now) < 400 * 86_400,
              let second = zone.nextDaylightSavingTimeTransition(after: first), second.timeIntervalSince(first) < 400 * 86_400
        else { return plain }
        let afterFirst = zone.secondsFromGMT(for: first)
        let afterSecond = zone.secondsFromGMT(for: second)
        let (on, off) = afterFirst > afterSecond ? (first, second) : (second, first)
        let rule = TimeZoneRule(standard: min(afterFirst, afterSecond), summer: max(afterFirst, afterSecond),
                                start: change(at: on, in: zone), end: change(at: off, in: zone))
        // Rules that move from year to year can't be written like this. Then the current offset has to do,
        // and the app sends it again when it changes.
        for step in stride(from: 0, through: 365 * 4, by: 1) {
            let date = now.addingTimeInterval(Double(step) * 6 * 3_600)
            if rule.secondsFromGMT(at: date) != zone.secondsFromGMT(for: date) { return plain }
        }
        return rule
    }

    private static func change(at date: Date, in zone: TimeZone) -> Change {
        let before = Double(zone.secondsFromGMT(for: date.addingTimeInterval(-1)))
        let wall = date.addingTimeInterval(before)
        let parts = utc.dateComponents([.month, .day, .weekday, .hour, .minute], from: wall)
        let days = utc.range(of: .day, in: .month, for: wall)?.count ?? 30
        let day = parts.day ?? 1
        var week = day + 7 > days ? 5 : (day - 1) / 7 + 1
        // The fourth one can also be the last one. The same change a year later tells which is meant.
        if week == 5, day <= 28,
           let next = zone.nextDaylightSavingTimeTransition(after: date.addingTimeInterval(300 * 86_400)) {
            let later = next.addingTimeInterval(Double(zone.secondsFromGMT(for: next.addingTimeInterval(-1))))
            let laterDay = utc.component(.day, from: later)
            let laterDays = utc.range(of: .day, in: .month, for: later)?.count ?? 30
            if utc.component(.month, from: later) == parts.month, laterDay + 7 <= laterDays {
                week = 4
            }
        }
        return Change(month: parts.month ?? 1, week: week, weekday: (parts.weekday ?? 1) - 1,
                      time: (parts.hour ?? 0) * 3_600 + (parts.minute ?? 0) * 60)
    }

    fileprivate static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    fileprivate static func clock(_ seconds: Int) -> String {
        let hours = abs(seconds) / 3_600
        let minutes = abs(seconds) % 3_600 / 60
        return minutes == 0 ? "\(hours)" : "\(hours):" + String(format: "%02d", minutes)
    }

    /// The other way round than usual: "-1" is UTC+1.
    fileprivate static func offset(_ seconds: Int) -> String {
        (seconds > 0 ? "-" : "") + clock(seconds)
    }
}
