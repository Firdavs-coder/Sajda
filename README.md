![Sajda](banner.png)

# Sajda

A lightweight macOS menu bar app for Islamic prayer times.

Sajda lives in your menu bar and shows the current prayer at a glance. Click it for today's full schedule, countdown ring, and location — with optional desktop widgets.

## Features

- **Menu bar** — current active prayer name and time, always visible
- **Daily schedule** — Fajr, Sunrise, Dhuhr, Asr, Maghrib, Isha
- **Countdown ring** — time remaining until the next prayer
- **Location caching** — remembers your location; only re-fetches if you move more than 5 km
- **Prayer notifications** — system notification at each prayer time
- **Hijri & Gregorian dates**
- **Desktop widgets** — small, medium, and large, with a sky that follows the time of day, a live countdown, and support for the clear and tinted widget styles in macOS 26
- **Local calculation rules** — the method used by the authority nearest to you, instead of one method for the whole world
- **Works offline** — a week of times is saved, so the app and widgets keep going without a connection
- **Launch at login** — reappears after reboot
- **IP fallback** — approximates location via IP when GPS is unavailable

## Widgets

![Sajda widgets in large, medium and small sizes](docs/widgets.png)

Every size shows the next prayer, a live countdown and how far along you are toward it. Medium adds the five daily prayers, and large adds Sunrise and the Gregorian and Hijri dates.

The background follows the day, from dawn through to night:

![The small widget in its six skies: dawn, morning, midday, afternoon, sunset and night](docs/widget-skies.png)

## Requirements

- macOS 14.0 or later
- Xcode 15+ (to build from source)

## Install

### Download (easiest)

1. Go to [Releases](https://github.com/Firdavs-coder/Sajda/releases/latest) and download `Sajda.dmg`
2. Open the DMG and drag **Sajda** into **Applications**
3. Launch the app — it appears in the menu bar

> **First launch:** macOS may show a security prompt. Open **System Settings → Privacy & Security** and click **Open Anyway**.

### Build from source

```bash
open Sajda.xcodeproj
```

Select the **Sajda** scheme and run (⌘R).

### Create a DMG

```bash
./scripts/make-dmg.sh
```

Output: `dist/Sajda.dmg`

## Usage

1. Launch **Sajda** — the current prayer appears in the menu bar
2. Click it for the full day panel with countdown ring
3. Allow **Location** when prompted (saved for future launches)
4. Allow **Notifications** to receive an alert at each prayer time
5. Add a **Sajda** widget from the macOS widget gallery (optional). Widgets follow your location when Location Services is allowed for Sajda, and otherwise use a city-level estimate

## Privacy

Prayer times are fetched from the [Aladhan API](https://aladhan.com/prayer-times-api). Your location coordinates are stored locally on your device only (in `UserDefaults`) and are never sent to any Sajda server. Location is used solely to request prayer times for your area, and coordinates are rounded to about 100 m before they are sent. When precise location is unavailable, [ipwho.is](https://ipwho.is) is asked for a city-level estimate.

## Calculation method

Sajda lets Aladhan choose the calculation method of the authority nearest to you (for example Umm Al-Qura in Saudi Arabia, Diyanet in Türkiye, ISNA in North America). Two regions are set explicitly, based on your Mac's time zone, because the nearest authority does not match local practice there:

- **Central Asia** — Fajr 15°, Isha 15°, Hanafi Asr
- **Pakistan, Afghanistan, Bangladesh, India, Nepal** — University of Islamic Sciences, Karachi, Hanafi Asr

Everywhere else Asr uses the standard (Shafi'i, Maliki, Hanbali) shadow length. Hover over "All times are local" in the menu bar panel to see the method in use.

## License

[MIT](LICENSE)
