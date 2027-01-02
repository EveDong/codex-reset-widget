# Reset Watch

**English** · [简体中文](README.zh-CN.md)

Track Codex resets and your remaining quota on the Mac desktop. A native WidgetKit widget shows the next reset in your local time. The menu bar app keeps the schedule up to date and sends alerts when a reset is announced, rescheduled, or confirmed.

<p>
  <img src="Docs/medium-en.png" width="344" alt="Medium widget showing the next announced reset and the percentage of weekly quota remaining" />
  <img src="Docs/large-en.png" width="344" alt="Large widget listing three upcoming resets and the weekly quota reset time" />
</p>

The medium widget highlights the next reset. The large widget lists up to three. Both show the total when several resets are scheduled. The previews use sample data.

The widget, menu bar, and new alerts follow your Mac’s preferred language. If you use Chinese, you’ll see Simplified Chinese. Otherwise, you’ll see English. Dates and weekdays follow the display language. Times use your local time zone and a 24-hour clock.

## Data sources and credits

**Site-wide resets.** Thanks to the maintainers of [Codex Reset](https://codex-reset.com/) for sharing reset announcements. The [forecast](https://codex-reset.com/api/forecast) and [event timeline](https://codex-reset.com/api/timeline) supply scheduled times and reset confirmations. Click **codex-reset.com** on the desktop card or choose **Open Codex Reset** in the menu bar to visit the site.

**Early announcements.** When no announcement is pending, the menu bar app can recognize a few explicit statements in [Tibo’s public posts](https://codex-reset.com/api/feed), such as “Tomorrow = Reset”. The desktop card shows **Tibo post · Time TBD** and the widget shows **Time TBD**. The app never infers an exact time from a post. The notice expires 48 hours after publication and clears sooner if a reset is confirmed. Choose **Original announcements** in the menu bar to read the post. The app caches only the post ID and publication time.

**Personal quota.** The official Codex CLI on your Mac supplies your remaining quota and personal reset time. Reset Watch never sends account details, quota readings, chats, or tokens to codex-reset.com. See [Security and privacy](SECURITY.md).

**Reusing the data.** Personal use requires no visible credit. If you republish the data, credit [codex-reset.com](https://codex-reset.com/) with a link wherever you display it. See the site's [API and attribution guidelines](https://codex-reset.com/developers).

Reset Watch is an independent project with no affiliation with OpenAI. The OpenAI logo identifies the service.

## Build and run

Use an Apple silicon Mac running macOS 14 or later, a Swift 6 toolchain, and a macOS SDK that includes `LightweightCodeRequirements`. The build requires no third-party libraries.

Review the scripts, then run these commands from the repository root.

```sh
./Scripts/test.sh
./Scripts/build.sh
open ".build/Reset Watch.app"
```

The build uses an ad hoc signature. For daily use, quit the test copy, move the app to `/Applications`, and open it there so macOS registers a single copy.

## Set up the widget and alerts

1. Right-click the desktop and choose **Edit Widgets**. Search for **Reset Watch** or **Codex Reset** and add the medium or large widget.
2. Click the circular arrow in the menu bar. Open **All announcements** to see or copy the full schedule with UTC offsets. Use **Site-wide alerts** and **Personal reminders** to set site-wide and personal alerts separately.
3. Choose **Test notification** to check the banner. You can enable macOS notifications and launch at login independently. Keep the menu bar app running to receive alerts.

**Personal quota is optional.** Install the official ChatGPT or Codex app in `/Applications` and sign in to Codex to see your quota. Public announcements still work if Reset Watch cannot verify a bundled Codex CLI.

To hide the percentage and personal reset time on the widget, uncheck **Show personal quota in widget**. The menu bar and personal alerts stay active. Check the desktop before sharing your screen because macOS may delay the refresh.

## Read the widget

| Label | Meaning |
| --- | --- |
| Expected by | The announcement gives an estimated deadline. The actual reset may be earlier or later. The widget removes this entry at the displayed time. |
| Scheduled for | The announcement specifies a time for this reset. |
| Last site-wide reset | The community feed reported this event. Check the personal quota returned by Codex for your own account. |
| Weekly quota remaining | The widget prefers the weekly window and shows only limits reported for your account. It never assumes a five-hour limit. |
| Time TBD | An announcement has no usable time yet. It stays visible for up to 48 hours and clears when a reset is confirmed. |
| Cached | The data is old or a refresh failed. Check the menu bar for sync status. |

The bar shows how much quota remains. At 15% or below, it switches to a warning color. The percentage and bar remain readable in monochrome.

## Timing and refresh

- Times follow your Mac’s time zone. Notifications use the UTC offset in effect at each event, including across daylight saving changes.
- The first sync records the current schedule. Later alerts follow your settings. Personal reminders default to the reset time. You can also choose 30 minutes before the reset, or both.
- Reset Watch merges announcements for the same minute. If it cannot determine the date or time zone, it keeps the announcement and links to the source when available. It may miss a cancellation, a change announced in a separate post, or an unusually worded time.
- The menu bar app normally makes one public request about every 75 seconds, rotating among forecasts, the timeline, and posts. It checks personal quota about every 10 minutes, at expiry, and after a site-wide reset.
- Polling pauses during sleep. The menu bar app waits longer after failures and retries on wake. Its public requests remain at least 61 seconds apart and respect the server’s `Retry-After` deadline.
- WidgetKit controls desktop refreshes. With the app closed, the widget can query only the forecast endpoint. Reopen the app for the full schedule and personal reminders.

## Development

| Directory | Contents |
| --- | --- |
| [Sources/App](Sources/App) | Menu bar, notifications, optional desktop card, and widget snapshot updates |
| [Sources/Core](Sources/Core) | Schedule merging, time parsing, duplicate detection, and quota reads |
| [Sources/Shared](Sources/Shared) | Network policy, snapshot format, time formatting, and [colors](Sources/Shared/WatchColor.swift) |
| [Sources/Widget](Sources/Widget) | WidgetKit timelines, SwiftUI views, and monochrome support |
| [Tests](Tests) | Mock CLI, public data fixtures, time zones, permissions, networking, and UI tests |

Tests run offline without an account. They render eight states per language in `.build/`, from `preview-en0.png` through `preview-en7.png` in English and `preview0.png` through `preview7.png` in Chinese. The images above use English previews 2 and 3. See [Security and privacy](SECURITY.md) for data flows, signing, and release guidance.
