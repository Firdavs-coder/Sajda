import CoreLocation
import SwiftUI
import WidgetKit

// MARK: - Timeline

struct SajdaTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> SajdaWidgetEntry {
        SajdaWidgetEntry(date: .now, schedule: .sample(), errorMessage: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (SajdaWidgetEntry) -> Void) {
        // The gallery wants something instantly: real times if we have them.
        let now = Date()
        let cached = PrayerScheduleCache.load().flatMap { $0.covers(now) ? $0 : nil }
        completion(SajdaWidgetEntry(date: now, schedule: cached ?? .sample(now: now), errorMessage: nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SajdaWidgetEntry>) -> Void) {
        Task {
            let now = Date()

            switch await WidgetScheduleLoader.load(now: now) {
            case .fresh(let schedule):
                let entries = Self.entries(for: schedule, from: now)
                completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(4 * 3_600))))

            case .cached(let schedule):
                // Offline or the API failed: keep showing saved times, retry soon.
                let entries = Self.entries(for: schedule, from: now)
                completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))

            case .failed(let message):
                let entry = SajdaWidgetEntry(date: now, schedule: nil, errorMessage: message)
                completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(15 * 60))))
            }
        }
    }

    /// One entry every ten minutes (so the progress bar moves) plus one exactly
    /// at each prayer time (so the next prayer and the sky switch on time).
    private static func entries(for schedule: PrayerSchedule, from now: Date) -> [SajdaWidgetEntry] {
        let horizon = now.addingTimeInterval(12 * 3_600)
        var dates: Set<Date> = [now]

        var tick = now.addingTimeInterval(10 * 60)
        while tick < horizon {
            dates.insert(tick)
            tick.addTimeInterval(10 * 60)
        }

        var cursor = now
        while let prayer = schedule.nextPrayer(after: cursor), prayer.date < horizon {
            dates.insert(prayer.date)
            cursor = prayer.date
        }

        return dates.sorted().map { SajdaWidgetEntry(date: $0, schedule: schedule, errorMessage: nil) }
    }
}

// MARK: - Loading

enum WidgetScheduleLoader {
    enum Result {
        case fresh(PrayerSchedule)
        case cached(PrayerSchedule)
        case failed(String)
    }

    static func load(now: Date) async -> Result {
        let cached = PrayerScheduleCache.load().flatMap { $0.covers(now) ? $0 : nil }

        guard let location = await WidgetLocation.resolve() else {
            if let cached { return .cached(cached) }
            return .failed("Your location could not be determined.")
        }

        do {
            let schedule = try await PrayerTimesService.fetchSchedule(
                latitude: location.latitude,
                longitude: location.longitude,
                locationName: location.name,
                now: now
            )
            PrayerScheduleCache.save(schedule)
            return .fresh(schedule)
        } catch {
            if let cached { return .cached(cached) }
            return .failed(error.localizedDescription)
        }
    }
}

// MARK: - Location

/// Where the widget is. Widgets cannot ask for permission themselves, so this
/// uses Location Services only when the user has already allowed it, then
/// falls back to a city-level lookup, then to the last place that worked.
enum WidgetLocation {
    struct Place: Codable {
        let latitude: Double
        let longitude: Double
        let name: String
    }

    private static let cacheKey = "sajda.widget.lastPlace"

    static func resolve() async -> Place? {
        let last = lastPlace

        if let location = await deviceLocation() {
            let place = Place(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                name: await name(for: location, fallback: last)
            )
            lastPlace = place
            return place
        }

        if let approximate = try? await ApproximateLocationService.fetch() {
            let place = Place(
                latitude: approximate.latitude,
                longitude: approximate.longitude,
                name: approximate.displayName
            )
            lastPlace = place
            return place
        }

        return last
    }

    private static var lastPlace: Place? {
        get {
            UserDefaults.standard.data(forKey: cacheKey)
                .flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
        }
        set {
            guard let newValue, let data = try? JSONEncoder().encode(newValue) else { return }
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    @MainActor
    private static func isAuthorized() -> Bool {
        CLLocationManager().isAuthorizedForWidgetUpdates
    }

    private static func deviceLocation() async -> CLLocation? {
        guard await isAuthorized() else { return nil }

        return await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let location = update.location { return location }
                    }
                } catch {}
                return nil
            }
            group.addTask {
                // Widgets get little time to build a timeline; do not wait long.
                try? await Task.sleep(for: .seconds(6))
                return nil
            }

            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func name(for location: CLLocation, fallback: Place?) async -> String {
        if let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first {
            let city = placemark.locality ?? placemark.subAdministrativeArea ?? placemark.administrativeArea

            switch (city, placemark.country) {
            case let (city?, country?) where city != country:
                return "\(city), \(country)"
            case let (city?, _):
                return city
            case let (_, country?):
                return country
            default:
                break
            }
        }

        // Geocoding failed: reuse the saved name if we have not really moved.
        if let fallback {
            let previous = CLLocation(latitude: fallback.latitude, longitude: fallback.longitude)
            if location.distance(from: previous) < 5_000 {
                return fallback.name
            }
        }

        return "Current Location"
    }
}

// MARK: - Widget

struct SajdaWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SajdaWidgetEntry

    var body: some View {
        SajdaWidgetContent(entry: entry, layout: layout)
            // Shown in full colour. When the desktop uses the clear or tinted
            // widget style, the system replaces this with its own glass.
            .containerBackground(for: .widget) {
                SkyBackground(phase: entry.skyPhase)
            }
    }

    private var layout: SajdaWidgetLayout {
        switch family {
        case .systemSmall: .small
        case .systemLarge, .systemExtraLarge: .large
        default: .medium
        }
    }
}

struct SajdaWidget: Widget {
    let kind = "SajdaPrayerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SajdaTimelineProvider()) { entry in
            SajdaWidgetView(entry: entry)
        }
        .configurationDisplayName("Prayer Times")
        .description("The next prayer and today's times for where you are.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct SajdaWidgetBundle: WidgetBundle {
    var body: some Widget {
        SajdaWidget()
    }
}
