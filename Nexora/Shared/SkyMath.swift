import Foundation

// Sun and moon, for the widget and for the app's Overview.

/// Where the sun and moon are worked out: the spot saved in More → Widget, else a guess from the time zone.
struct SkySpot: Equatable {
    var latitude: Double
    var longitude: Double

    init(settings: ConnectionSettings) {
        if let latitude = settings.homeLatitude, let longitude = settings.homeLongitude {
            self.latitude = latitude
            self.longitude = longitude
        } else {
            let zone = TimeZone.current
            let standardOffset = Double(zone.secondsFromGMT()) - zone.daylightSavingTimeOffset()
            latitude = 37
            longitude = standardOffset / 3600 * 15
        }
    }
}

/// One day's sunrise and sunset, and the moon phase in degrees (0 new, 90 first quarter, 180 full, 270 last quarter).
struct SkyDay: Codable {
    var day: String
    var latitude: Double
    var longitude: Double
    var sunrise: Date?
    var sunset: Date?
    var moonDegrees: Double

    func isDay(at date: Date) -> Bool {
        guard let sunrise, let sunset else { return false }
        return date >= sunrise && date < sunset
    }

    /// 0 new … 0.5 full … 1 new
    var moonPhase: Double {
        moonDegrees / 360
    }
}

/// The phone's own sums. The widget uses them when MET Norway can't be reached.
enum SkyMath {
    static func day(for date: Date, spot: SkySpot) -> SkyDay {
        let times = sunTimes(on: date, latitude: spot.latitude, longitude: spot.longitude)
        return SkyDay(day: "", latitude: spot.latitude, longitude: spot.longitude,
                      sunrise: times.sunrise, sunset: times.sunset, moonDegrees: moonDegrees(at: date))
    }

    /// NOAA's sunrise equation; within a few minutes of MET Norway.
    static func sunTimes(on date: Date, latitude: Double, longitude: Double) -> (sunrise: Date?, sunset: Date?) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .current
        let parts = local.dateComponents([.year, .month, .day], from: date)
        var midnight = DateComponents()
        midnight.year = parts.year
        midnight.month = parts.month
        midnight.day = parts.day
        guard let dayStartUTC = utc.date(from: midnight) else { return (nil, nil) }

        let dayOfYear = Double(utc.ordinality(of: .day, in: .year, for: dayStartUTC) ?? 1)
        let g = 2 * Double.pi / 365 * (dayOfYear - 1)
        var eq = 0.000075
        eq += 0.001868 * cos(g)
        eq -= 0.032077 * sin(g)
        eq -= 0.014615 * cos(2 * g)
        eq -= 0.040849 * sin(2 * g)
        let equationOfTime = 229.18 * eq

        var declination = 0.006918
        declination -= 0.399912 * cos(g)
        declination += 0.070257 * sin(g)
        declination -= 0.006758 * cos(2 * g)
        declination += 0.000907 * sin(2 * g)
        declination -= 0.002697 * cos(3 * g)
        declination += 0.00148 * sin(3 * g)

        let lat = latitude * Double.pi / 180
        let zenith = 90.833 * Double.pi / 180
        let cosHourAngle = cos(zenith) / (cos(lat) * cos(declination)) - tan(lat) * tan(declination)
        guard cosHourAngle > -1, cosHourAngle < 1 else { return (nil, nil) }
        let hourAngle = acos(cosHourAngle) * 180 / Double.pi

        let sunriseMinutes = 720 - 4 * (longitude + hourAngle) - equationOfTime
        let sunsetMinutes = 720 - 4 * (longitude - hourAngle) - equationOfTime
        return (dayStartUTC.addingTimeInterval(sunriseMinutes * 60), dayStartUTC.addingTimeInterval(sunsetMinutes * 60))
    }

    /// Where the moon is in its 29.53-day cycle, from a known new moon (6 January 2000, 18:14 UTC).
    static func moonDegrees(at date: Date) -> Double {
        let knownNewMoon = Date(timeIntervalSince1970: 947_182_440)
        let cycle = 29.530588853 * 86_400
        var fraction = date.timeIntervalSince(knownNewMoon).truncatingRemainder(dividingBy: cycle) / cycle
        if fraction < 0 {
            fraction += 1
        }
        return fraction * 360
    }
}
