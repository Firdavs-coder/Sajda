import Foundation

// MARK: - Model

struct PrayerTime: Identifiable, Equatable, Codable {
    let name: PrayerName
    /// Clock time in the schedule's time zone, formatted for the user's locale.
    let time: String
    var date: Date

    var id: String { name.rawValue }
}

enum PrayerName: String, CaseIterable, Equatable, Codable {
    case fajr = "Fajr"
    case sunrise = "Sunrise"
    case dhuhr = "Dhuhr"
    case asr = "Asr"
    case maghrib = "Maghrib"
    case isha = "Isha"

    var symbolName: String {
        switch self {
        case .fajr:
            "sunrise.fill"
        case .sunrise:
            "sun.max"
        case .dhuhr:
            "sun.max.fill"
        case .asr:
            "cloud.sun.fill"
        case .maghrib:
            "sunset.fill"
        case .isha:
            "moon.stars.fill"
        }
    }
}

/// One calendar day of prayer times.
struct PrayerDay: Equatable, Codable {
    /// Midnight that starts this day in the schedule's time zone.
    let start: Date
    /// e.g. "Fri, 18 Dec 2026"
    let readableDate: String
    /// e.g. "9 Rajab 1448"
    let hijriDate: String
    let prayers: [PrayerTime]
}

/// Several consecutive days of prayer times for one place, so "next" and
/// "previous" stay exact across midnight and the app keeps working offline.
struct PrayerSchedule: Equatable, Codable {
    let locationName: String
    let calculationMethod: String
    let timezoneIdentifier: String
    let latitude: Double
    let longitude: Double
    let fetchedAt: Date
    /// Consecutive days in ascending order. Never empty.
    let days: [PrayerDay]

    var timezone: TimeZone {
        TimeZone(identifier: timezoneIdentifier) ?? .current
    }

    /// The day that contains `date` (clamped to the fetched range).
    func day(at date: Date = .now) -> PrayerDay {
        days.last { $0.start <= date } ?? days[0]
    }

    var prayers: [PrayerTime] { day().prayers }
    var readableDate: String { day().readableDate }
    var hijriDate: String { day().hijriDate }

    private var allPrayers: [PrayerTime] {
        days.flatMap(\.prayers)
    }

    func nextPrayer(after date: Date = .now) -> PrayerTime? {
        if let next = allPrayers.first(where: { $0.date > date }) {
            return next
        }

        // Past the fetched range: repeat the last known day.
        guard var candidate = days.last?.prayers.first else { return nil }
        let daysAhead = (date.timeIntervalSince(candidate.date) / 86_400).rounded(.down) + 1
        candidate.date = candidate.date.addingTimeInterval(daysAhead * 86_400)
        return candidate
    }

    /// Prayer that most recently started at or before `date`.
    func previousPrayer(before date: Date = .now) -> PrayerTime? {
        if let previous = allPrayers.last(where: { $0.date <= date }) {
            return previous
        }

        // Before the fetched range: repeat the first known day.
        guard var candidate = days.first?.prayers.last else { return nil }
        let daysBack = (candidate.date.timeIntervalSince(date) / 86_400).rounded(.down) + 1
        candidate.date = candidate.date.addingTimeInterval(-daysBack * 86_400)
        return candidate
    }

    /// 0…1 progress from the previous prayer toward the next one.
    func progress(toward next: PrayerTime?, at date: Date = .now) -> Double {
        guard let next, let previous = previousPrayer(before: date) else { return 0 }

        let total = next.date.timeIntervalSince(previous.date)
        guard total > 0 else { return 0 }

        let elapsed = date.timeIntervalSince(previous.date)
        return min(1, max(0, elapsed / total))
    }

    /// Whether real (not extrapolated) times are available around `date`.
    func covers(_ date: Date) -> Bool {
        let prayers = allPrayers
        guard let first = prayers.first, let last = prayers.last else { return false }
        return first.date <= date && date < last.date
    }

    /// True when the data is old or about to run out and should be fetched again.
    func needsRefresh(at date: Date = .now) -> Bool {
        date.timeIntervalSince(fetchedAt) > 6 * 3_600 || !covers(date.addingTimeInterval(36 * 3_600))
    }
}

// MARK: - Clock formatting

enum PrayerClock {
    /// "17:50" or "5:50 PM", following the user's 12/24-hour setting.
    static func text(
        for date: Date,
        in timeZone: TimeZone,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = timeZone
        style.locale = locale
        return date.formatted(style)
    }

    /// Splits a clock string so the digits can be drawn large and the AM/PM
    /// marker small. `prefix` and `suffix` are empty in 24-hour locales.
    static func parts(
        for date: Date,
        in timeZone: TimeZone,
        locale: Locale = .autoupdatingCurrent
    ) -> (prefix: String, digits: String, suffix: String) {
        let full = text(for: date, in: timeZone, locale: locale)

        guard let range = full.range(of: #"\d{1,2}[:.]\d{2}"#, options: .regularExpression) else {
            return ("", full, "")
        }

        let trimmed: (Substring) -> String = {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\u{202F}", with: "")
        }
        return (trimmed(full[..<range.lowerBound]), String(full[range]), trimmed(full[range.upperBound...]))
    }
}

// MARK: - Regional conventions

/// Which calculation rules to ask the API for.
///
/// By default Aladhan picks the authority geographically nearest to the
/// coordinates, which is right almost everywhere. It is wrong where the nearest
/// authority follows a different tradition, so those regions are pinned here.
struct PrayerConvention: Equatable {
    /// Extra query items; empty means "let the API choose".
    let queryItems: [URLQueryItem]
    /// Replaces the API's method name when the method is a custom one.
    let label: String?
    let usesHanafiAsr: Bool

    static let automatic = PrayerConvention(queryItems: [], label: nil, usesHanafiAsr: false)

    static func current(timeZoneIdentifier: String = TimeZone.current.identifier) -> PrayerConvention {
        if centralAsia.contains(timeZoneIdentifier) {
            // The nearest authority is Tehran, whose later Maghrib does not match
            // local practice. The region's muftiates use 15° twilight angles.
            return PrayerConvention(
                queryItems: [
                    URLQueryItem(name: "method", value: "99"),
                    URLQueryItem(name: "methodSettings", value: "15,null,15"),
                    URLQueryItem(name: "school", value: "1")
                ],
                label: "Fajr 15°, Isha 15°",
                usesHanafiAsr: true
            )
        }

        if southAsia.contains(timeZoneIdentifier) {
            return PrayerConvention(
                queryItems: [
                    URLQueryItem(name: "method", value: "1"),
                    URLQueryItem(name: "school", value: "1")
                ],
                label: nil,
                usesHanafiAsr: true
            )
        }

        return .automatic
    }

    private static let centralAsia: Set<String> = [
        "Asia/Tashkent", "Asia/Samarkand",
        "Asia/Almaty", "Asia/Qyzylorda", "Asia/Qostanay", "Asia/Aqtobe",
        "Asia/Aqtau", "Asia/Atyrau", "Asia/Oral",
        "Asia/Bishkek", "Asia/Dushanbe", "Asia/Ashgabat"
    ]

    private static let southAsia: Set<String> = [
        "Asia/Karachi", "Asia/Kabul", "Asia/Dhaka",
        "Asia/Kolkata", "Asia/Calcutta", "Asia/Kathmandu"
    ]
}

// MARK: - Service

enum PrayerTimesService {
    /// Days fetched after today. One request covers the whole range.
    private static let daysAhead = 7

    static func fetchSchedule(
        latitude: Double,
        longitude: Double,
        locationName: String,
        now: Date = .now
    ) async throws -> PrayerSchedule {
        let calendar = Calendar(identifier: .gregorian)
        // Start a day early so "previous prayer" is exact before Fajr.
        let first = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        let last = calendar.date(byAdding: .day, value: daysAhead, to: now) ?? now

        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "dd-MM-yyyy"

        let convention = PrayerConvention.current()
        let range = "from/\(dayFormatter.string(from: first))/to/\(dayFormatter.string(from: last))"
        var components = URLComponents(string: "https://api.aladhan.com/v1/calendar/\(range)")!
        components.queryItems = [
            // ~100 m precision is plenty for prayer times and keeps the request coarse.
            URLQueryItem(name: "latitude", value: String(format: "%.3f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.3f", longitude)),
            URLQueryItem(name: "iso8601", value: "true")
        ] + convention.queryItems

        guard let endpoint = components.url else {
            throw PrayerTimesError.badResponse
        }

        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw PrayerTimesError.badResponse
        }

        let decoded = try JSONDecoder().decode(AladhanCalendarResponse.self, from: data)
        return try decoded.schedule(
            locationName: locationName,
            latitude: latitude,
            longitude: longitude,
            convention: convention,
            fetchedAt: now
        )
    }
}

enum PrayerTimesError: LocalizedError {
    case badResponse
    case missingDate

    var errorDescription: String? {
        switch self {
        case .badResponse:
            "Prayer times could not be loaded."
        case .missingDate:
            "Prayer time data was incomplete."
        }
    }
}

// MARK: - Offline cache

/// Last fetched schedule, kept so the app and widget can show times
/// immediately and while offline. Each process has its own copy.
enum PrayerScheduleCache {
    private static let key = "sajda.cachedSchedule.v2"

    static func load(defaults: UserDefaults = .standard) -> PrayerSchedule? {
        guard let data = defaults.data(forKey: key),
              let schedule = try? JSONDecoder().decode(PrayerSchedule.self, from: data),
              schedule.days.isEmpty == false else {
            return nil
        }
        return schedule
    }

    static func save(_ schedule: PrayerSchedule, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(schedule) else { return }
        defaults.set(data, forKey: key)
    }
}

// MARK: - Sample data

extension PrayerSchedule {
    /// Fixture for previews and the widget gallery: a plausible timetable for
    /// yesterday, today and tomorrow around `now`.
    static func sample(now: Date = .now, timeZone: TimeZone = .current) -> PrayerSchedule {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)

        let table: [(PrayerName, Int, Int)] = [
            (.fajr, 5, 58), (.sunrise, 7, 32), (.dhuhr, 12, 19),
            (.asr, 15, 14), (.maghrib, 17, 41), (.isha, 19, 6)
        ]

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = timeZone
        dateFormatter.dateFormat = "E, d MMM yyyy"

        let days = (-1...1).map { offset -> PrayerDay in
            let start = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let prayers = table.map { name, hour, minute -> PrayerTime in
                let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start) ?? start
                return PrayerTime(name: name, time: PrayerClock.text(for: date, in: timeZone), date: date)
            }
            return PrayerDay(
                start: start,
                readableDate: dateFormatter.string(from: start),
                hijriDate: "9 Rajab 1448",
                prayers: prayers
            )
        }

        return PrayerSchedule(
            locationName: "Makkah",
            calculationMethod: "Umm Al-Qura University, Makkah",
            timezoneIdentifier: timeZone.identifier,
            latitude: 21.4225,
            longitude: 39.8262,
            fetchedAt: now,
            days: days
        )
    }
}

// MARK: - Aladhan response

private struct AladhanCalendarResponse: Decodable {
    let data: [AladhanDay]

    func schedule(
        locationName: String,
        latitude: Double,
        longitude: Double,
        convention: PrayerConvention,
        fetchedAt: Date
    ) throws -> PrayerSchedule {
        guard let meta = data.first?.meta else {
            throw PrayerTimesError.missingDate
        }

        let timezone = TimeZone(identifier: meta.timezone) ?? .current
        let days = data
            .compactMap { $0.day(timezone: timezone) }
            .sorted { $0.start < $1.start }

        guard days.isEmpty == false else {
            throw PrayerTimesError.missingDate
        }

        var method = convention.label ?? meta.method.name
        if convention.usesHanafiAsr {
            method += ", Hanafi Asr"
        }

        return PrayerSchedule(
            locationName: locationName,
            calculationMethod: method,
            timezoneIdentifier: meta.timezone,
            latitude: latitude,
            longitude: longitude,
            fetchedAt: fetchedAt,
            days: days
        )
    }
}

private struct AladhanDay: Decodable {
    let timings: [String: String]
    let date: AladhanDate
    let meta: AladhanMeta

    func day(timezone: TimeZone) -> PrayerDay? {
        let dayParser = DateFormatter()
        dayParser.calendar = Calendar(identifier: .gregorian)
        dayParser.locale = Locale(identifier: "en_US_POSIX")
        dayParser.timeZone = timezone
        dayParser.dateFormat = "dd-MM-yyyy"

        guard let start = dayParser.date(from: date.gregorian.date) else { return nil }

        let timeParser = ISO8601DateFormatter()
        let prayers = PrayerName.allCases.compactMap { name -> PrayerTime? in
            guard let raw = timings[name.rawValue],
                  let date = timeParser.date(from: raw) else { return nil }
            return PrayerTime(name: name, time: PrayerClock.text(for: date, in: timezone), date: date)
        }

        // A day with gaps would make "next prayer" skip silently; drop it instead.
        guard prayers.count == PrayerName.allCases.count else { return nil }

        let display = DateFormatter()
        display.locale = Locale(identifier: "en_US_POSIX")
        display.timeZone = timezone
        display.dateFormat = "E, d MMM yyyy"

        let hijriDay = Int(date.hijri.day).map(String.init) ?? date.hijri.day

        return PrayerDay(
            start: start,
            readableDate: display.string(from: start),
            hijriDate: "\(hijriDay) \(date.hijri.month.en) \(date.hijri.year)",
            prayers: prayers
        )
    }
}

private struct AladhanDate: Decodable {
    let hijri: HijriDate
    let gregorian: GregorianDate
}

private struct GregorianDate: Decodable {
    let date: String
}

private struct HijriDate: Decodable {
    let day: String
    let month: HijriMonth
    let year: String
}

private struct HijriMonth: Decodable {
    let en: String
}

private struct AladhanMeta: Decodable {
    let timezone: String
    let method: CalculationMethod
}

private struct CalculationMethod: Decodable {
    let name: String
}
