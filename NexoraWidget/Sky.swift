import Foundation

/// Sunrise, sunset and moon phase from MET Norway's free Sunrise 3.0 service, once a day.
/// When it can't be reached, the phone works them out itself.
enum SkyService {
    private static let cacheKey = "skyDay"

    static func day(for date: Date, at spot: SkySpot) async -> SkyDay {
        let key = dayKey(date)
        if let cached = cached(),
           cached.day == key,
           abs(cached.latitude - spot.latitude) < 0.01,
           abs(cached.longitude - spot.longitude) < 0.01 {
            return cached
        }

        var result = SkyMath.day(for: date, spot: spot)
        result.day = key
        let offset = offsetText(for: date)
        async let sunJSON = fetch("sun", spot: spot, day: key, offset: offset)
        async let moonJSON = fetch("moon", spot: spot, day: key, offset: offset)
        let sun = await sunJSON
        let moon = await moonJSON

        var fromInternet = 0
        if let properties = sun?["properties"] as? [String: Any] {
            if let text = (properties["sunrise"] as? [String: Any])?["time"] as? String, let time = parseTime(text) {
                result.sunrise = time
                fromInternet += 1
            }
            if let text = (properties["sunset"] as? [String: Any])?["time"] as? String, let time = parseTime(text) {
                result.sunset = time
                fromInternet += 1
            }
        }
        if let properties = moon?["properties"] as? [String: Any], let degrees = properties["moonphase"] as? Double {
            result.moonDegrees = degrees
            fromInternet += 1
        }
        // Keep only a full answer from MET Norway, so a failed day is asked again on the next refresh.
        if fromInternet == 3 {
            save(result)
        }
        return result
    }

    private static func fetch(_ kind: String, spot: SkySpot, day: String, offset: String) async -> [String: Any]? {
        let text = "https://api.met.no/weatherapi/sunrise/3.0/" + kind
            + String(format: "?lat=%.4f&lon=%.4f", spot.latitude, spot.longitude)
            + "&date=" + day + "&offset=" + offset
        guard let url = URL(string: text) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        // MET Norway asks every app to say who it is.
        request.setValue("Nexora/1.4 github.com/amine-builds/Nexora", forHTTPHeaderField: "User-Agent")
        guard let result = try? await URLSession.shared.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any] else { return nil }
        return object
    }

    private static func dayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// "+01:00" written as "%2B01:00", since a bare "+" in a URL query reads as a space.
    private static func offsetText(for date: Date) -> String {
        let seconds = TimeZone.current.secondsFromGMT(for: date)
        let sign = seconds < 0 ? "-" : "%2B"
        let minutes = abs(seconds) / 60
        return sign + String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// MET Norway writes times like "2026-11-26T07:12+01:00".
    private static func parseTime(_ text: String) -> Date? {
        let short = DateFormatter()
        short.locale = Locale(identifier: "en_US_POSIX")
        short.dateFormat = "yyyy-MM-dd'T'HH:mmXXXXX"
        if let date = short.date(from: text) {
            return date
        }
        return ISO8601DateFormatter().date(from: text)
    }

    private static func cached() -> SkyDay? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(SkyDay.self, from: data)
    }

    private static func save(_ day: SkyDay) {
        guard let data = try? JSONEncoder().encode(day) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey)
    }
}
