# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Run

Open in Xcode:
```bash
open Sajda.xcodeproj
```

Select the **Sajda** scheme and press ⌘R to run.

Build a release DMG:
```bash
./scripts/make-dmg.sh
```

Output lands at `dist/Sajda.dmg`. The script uses `CODE_SIGN_IDENTITY="-"` (ad-hoc signing) so no Apple Developer account is required.

## Architecture

Sajda is a macOS 14+ menu bar app with a companion WidgetKit extension. There are two targets and one shared module:

**Sajda (main app)**
- `SajdaApp.swift` — `@main` entry point. Hosts a `MenuBarExtra` with `.window` style so the popover is a floating panel. Creates the single `PrayerTimesViewModel` and passes it into `ContentView`. Calls `LaunchAtLogin.enableOnFirstLaunchIfNeeded()` on first launch.
- `ContentView.swift` — SwiftUI view + `PrayerTimesViewModel`. The view model handles CoreLocation (with an 8-second timeout), reverse geocoding via `CLGeocoder`, and falls back to `ipwho.is` for an IP-based approximate location when GPS is unavailable. It loads at launch, shows the saved schedule first, and a `Timer` that fires every 30 s keeps `now` current and re-fetches when `schedule.needsRefresh()` (at most every 10 minutes). Notifications are scheduled for every upcoming prayer in the fetched days. The UI uses `TimelineView(.periodic(from:by:15))` for the countdown ring.
- `Sajda.entitlements` — location access under the hardened runtime.
- `LaunchAtLogin.swift` — thin wrapper around `SMAppService.mainApp` (ServiceManagement framework). Registers the app as a Login Item; `enableOnFirstLaunchIfNeeded()` auto-enables it on first launch via a `UserDefaults` flag (`sajda.didOfferLaunchAtLogin`).

**SajdaWidget**
- `SajdaWidget.swift` — WidgetKit plumbing. `SajdaTimelineProvider` builds an entry every 10 minutes plus one at each prayer time for the next 12 hours, and reloads after 4 hours. `WidgetLocation` resolves where the widget is (Location Services if already allowed → `ipwho.is` → last place that worked); `WidgetScheduleLoader` falls back to the saved schedule when the fetch fails.
- `SajdaWidgetViews.swift` — pure SwiftUI views with no dependency on the widget environment, so they can be rendered outside WidgetKit. `SkyPhase` picks the background gradient from the current prayer period. Small: next prayer, countdown, progress. Medium: the same plus the five prayers. Large: adds dates and Sunrise. Everything is drawn in white with opacity so the system's accented (clear/tinted) rendering works without a separate layout.
- `SajdaWidget.entitlements` — app sandbox (required for macOS to load the widget), network client, location.

**Shared**
- `PrayerTimes.swift` — all data types and networking, compiled into both targets:
  - `PrayerSchedule` / `PrayerDay` / `PrayerTime` / `PrayerName` — core value types. A schedule holds several consecutive days (yesterday through a week ahead), so `nextPrayer` / `previousPrayer` are exact across midnight.
  - `PrayerTimesService` — one request to `https://api.aladhan.com/v1/calendar/from/{date}/to/{date}` with `iso8601=true`. There is no default location.
  - `PrayerConvention` — calculation rules by time zone. Empty means Aladhan picks the nearest authority; Central and South Asia are pinned (see README).
  - `PrayerScheduleCache` — last schedule as JSON in `UserDefaults.standard`
  - `PrayerClock` — locale-aware clock strings (12/24-hour)
  - `PrayerSchedule.sample()` — fixture used for the widget placeholder and gallery
  - Private Decodable structs mirror the Aladhan API response shape
- `ApproximateLocation.swift` — `ipwho.is` city-level lookup, compiled into both targets
- `GlassPanel.swift` — `TransparentMenuBarWindow` NSViewRepresentable that gives the popover window a transparent background so the card's dark fill shows cleanly

## Key Constraints

- **App and widget do not share storage** — the app is ad-hoc signed, so there is no App Group. Each process keeps its own schedule cache and location in its own `UserDefaults.standard`, and the widget resolves its location itself.
- **Shared target** — the files in `Shared/` have membership in both the app and widget targets. Adding new shared types goes there. Files are listed explicitly in `project.pbxproj`, so a new file needs entries there.
- **Location fallback chain**: CoreLocation → `ipwho.is` IP geolocation → last known place. The widget cannot ask for location permission; it only uses it once the app has been granted it.
- **No user setting for calculation method or Asr school yet** — `PrayerConvention` decides from the time zone.
