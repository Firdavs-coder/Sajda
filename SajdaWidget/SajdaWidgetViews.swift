import SwiftUI
import WidgetKit

struct SajdaWidgetEntry: TimelineEntry {
    let date: Date
    let schedule: PrayerSchedule?
    let errorMessage: String?
}

enum SajdaWidgetLayout {
    case small, medium, large
}

// MARK: - Sky

/// The part of the day the widget is in, which picks its sky.
enum SkyPhase {
    case dawn, morning, midday, afternoon, sunset, night

    /// `current` is the prayer whose time most recently began.
    init(current: PrayerName?) {
        switch current {
        case .fajr: self = .dawn
        case .sunrise: self = .morning
        case .dhuhr: self = .midday
        case .asr: self = .afternoon
        case .maghrib: self = .sunset
        case .isha, nil: self = .night
        }
    }

    /// Top-to-bottom gradient. Every stop is dark enough for white text.
    var colors: [Color] {
        switch self {
        case .dawn:
            [Color(hex: 0x16204F), Color(hex: 0x3F3F87), Color(hex: 0xA65C82)]
        case .morning:
            [Color(hex: 0x1B55B5), Color(hex: 0x2E73CC), Color(hex: 0x3A84D4)]
        case .midday:
            [Color(hex: 0x0A58B0), Color(hex: 0x1473C2), Color(hex: 0x1E8AC9)]
        case .afternoon:
            [Color(hex: 0x23539C), Color(hex: 0x57699F), Color(hex: 0xB4743A)]
        case .sunset:
            [Color(hex: 0x2A1B5C), Color(hex: 0x86397A), Color(hex: 0xC65A30)]
        case .night:
            [Color(hex: 0x070B1E), Color(hex: 0x111838), Color(hex: 0x1E2658)]
        }
    }

    /// Where the sun or moon glow sits.
    var glowCenter: UnitPoint {
        switch self {
        case .dawn: UnitPoint(x: 0.15, y: 1.0)
        case .morning: UnitPoint(x: 0.25, y: 0.1)
        case .midday: UnitPoint(x: 0.6, y: -0.05)
        case .afternoon: UnitPoint(x: 0.9, y: 0.75)
        case .sunset: UnitPoint(x: 0.85, y: 1.05)
        case .night: UnitPoint(x: 0.85, y: 0.05)
        }
    }

    var glowOpacity: Double {
        self == .night ? 0.14 : 0.26
    }
}

struct SkyBackground: View {
    let phase: SkyPhase

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(colors: phase.colors, startPoint: .top, endPoint: .bottom)

                RadialGradient(
                    colors: [.white.opacity(phase.glowOpacity), .white.opacity(0)],
                    center: phase.glowCenter,
                    startRadius: 0,
                    endRadius: max(geometry.size.width, geometry.size.height) * 0.7
                )
            }
        }
    }
}

// MARK: - Content

struct SajdaWidgetContent: View {
    let entry: SajdaWidgetEntry
    let layout: SajdaWidgetLayout

    var body: some View {
        Group {
            if let schedule = entry.schedule, let next = schedule.nextPrayer(after: entry.date) {
                let model = PrayerWidgetModel(schedule: schedule, next: next, now: entry.date)

                switch layout {
                case .small: SmallPrayerWidget(model: model)
                case .medium: MediumPrayerWidget(model: model)
                case .large: LargePrayerWidget(model: model)
                }
            } else {
                UnavailableWidget(message: entry.errorMessage, compact: layout == .small)
            }
        }
        .foregroundStyle(.white)
    }
}

extension SajdaWidgetEntry {
    var skyPhase: SkyPhase {
        SkyPhase(current: schedule?.previousPrayer(before: date)?.name)
    }
}

/// Everything a layout needs for one moment in time.
struct PrayerWidgetModel {
    let schedule: PrayerSchedule
    let next: PrayerTime
    let now: Date

    /// Today, for the date header.
    var day: PrayerDay { schedule.day(at: now) }
    /// The day the list shows: the one the next prayer falls on, so after Isha
    /// the list already reads as tomorrow with Fajr's real time.
    var listDay: PrayerDay { schedule.day(at: next.date) }
    var progress: Double { schedule.progress(toward: next, at: now) }

    /// City without the country, for tight spaces.
    var shortLocation: String {
        schedule.locationName.components(separatedBy: ",").first ?? schedule.locationName
    }

    /// e.g. "Fri, 18 Dec" (the year adds nothing on a widget).
    var shortDate: String {
        day.readableDate.split(separator: " ").dropLast().joined(separator: " ")
    }

    func isNext(_ prayer: PrayerTime) -> Bool {
        prayer.name == next.name
    }

    func isPast(_ prayer: PrayerTime) -> Bool {
        prayer.date <= now
    }
}

// MARK: - Layouts

private struct SmallPrayerWidget: View {
    let model: PrayerWidgetModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LocationLabel(name: model.shortLocation)

            Spacer(minLength: 6)

            NextPrayerHero(model: model, timeSize: 38)

            ProgressBar(progress: model.progress)
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct MediumPrayerWidget: View {
    let model: PrayerWidgetModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                LocationLabel(name: model.shortLocation)

                Spacer(minLength: 6)

                NextPrayerHero(model: model, timeSize: 38)

                ProgressBar(progress: model.progress)
                    .padding(.top, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            // Sunrise is left out so the five prayers get room to breathe,
            // except while it is the next thing to happen.
            PrayerList(
                model: model,
                prayers: model.listDay.prayers.filter { $0.name != .sunrise || model.isNext($0) },
                rowHeight: 24
            )
                .frame(width: 148)
                .frame(maxHeight: .infinity)
        }
    }
}

private struct LargePrayerWidget: View {
    let model: PrayerWidgetModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                LocationLabel(name: model.schedule.locationName)
                Spacer(minLength: 8)
                Text(model.shortDate)
                    .font(.caption2.weight(.semibold))
                    .opacity(0.8)
                    .lineLimit(1)
            }

            Text(model.day.hijriDate)
                .font(.caption2.weight(.medium))
                .opacity(0.65)
                .lineLimit(1)
                .padding(.top, 2)

            NextPrayerHero(model: model, timeSize: 46)
                .padding(.top, 14)

            ProgressBar(progress: model.progress)
                .padding(.top, 10)

            PrayerList(model: model, prayers: model.listDay.prayers, rowHeight: 30)
                .frame(maxHeight: .infinity)
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Pieces

private struct LocationLabel: View {
    let name: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "location.fill")
                .font(.system(size: 8, weight: .bold))
            Text(name)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .opacity(0.85)
    }
}

/// Next prayer name, its time, and a live countdown.
private struct NextPrayerHero: View {
    let model: PrayerWidgetModel
    let timeSize: CGFloat

    var body: some View {
        let clock = PrayerClock.parts(for: model.next.date, in: model.schedule.timezone)
        let markerFont = Font.system(size: timeSize * 0.4, weight: .semibold, design: .rounded)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: model.next.name.symbolName)
                    .symbolRenderingMode(.hierarchical)
                    .font(.subheadline.weight(.semibold))
                Text(model.next.name.rawValue)
                    .font(.headline)
                    .lineLimit(1)
            }

            Text("\(Text(clock.prefix.isEmpty ? "" : clock.prefix + " ").font(markerFont))\(clock.digits)\(Text(clock.suffix.isEmpty ? "" : " " + clock.suffix).font(markerFont))")
            .font(.system(size: timeSize, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .widgetAccentable()

            // Counts down on its own between timeline entries.
            Text("in \(Text(model.next.date, style: .relative))")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .opacity(0.85)
        }
    }
}

private struct ProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.24))
                Capsule()
                    .fill(.white)
                    .frame(width: max(geometry.size.height, geometry.size.width * progress))
                    .widgetAccentable()
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

private struct PrayerList: View {
    let model: PrayerWidgetModel
    let prayers: [PrayerTime]
    let rowHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(prayers) { prayer in
                PrayerRow(
                    prayer: prayer,
                    isNext: model.isNext(prayer),
                    isPast: model.isPast(prayer),
                    minHeight: rowHeight
                )
                .frame(maxHeight: .infinity)
            }
        }
    }
}

private struct PrayerRow: View {
    let prayer: PrayerTime
    let isNext: Bool
    let isPast: Bool
    let minHeight: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: prayer.name.symbolName)
                .symbolRenderingMode(.hierarchical)
                .font(.caption.weight(.semibold))
                .frame(width: 18)

            Text(prayer.name.rawValue)
                .font(.caption.weight(isNext ? .bold : .medium))
                .lineLimit(1)

            Spacer(minLength: 4)

            Text(prayer.time)
                .font(.caption.weight(isNext ? .bold : .semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .opacity(isPast ? 0.65 : 1)
        .padding(.horizontal, 7)
        .frame(height: minHeight - 2)
        .background {
            if isNext {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.white.opacity(0.2))
            }
        }
    }
}

private struct UnavailableWidget: View {
    let message: String?
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "location.slash.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.title3.weight(.semibold))
                .padding(.bottom, 2)
            Text("Prayer times unavailable")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Text(message ?? "Sajda will try again shortly.")
                .font(.caption)
                .opacity(0.75)
                .lineLimit(compact ? 3 : 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Helpers

private extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
