# Reset Watch

**English** · [简体中文](README.zh-CN.md)

Track Codex resets and your remaining quota on the Mac desktop. A native WidgetKit widget shows the next reset in your local time. The menu bar app keeps the schedule up to date and sends alerts when a reset is announced, rescheduled, or confirmed.

<p>
  <img src="Docs/medium.png" width="344" alt="Medium widget showing the next announced reset and the percentage of weekly quota remaining" />
  <img src="Docs/large.png" width="344" alt="Large widget listing three upcoming resets and the weekly quota reset time" />
</p>

The medium widget highlights the next reset. The large widget lists up to three. Both show the total when several resets are scheduled. The previews use sample data. The app and widget currently display labels in Simplified Chinese.

Reset Watch is an independent project with no affiliation with OpenAI. The OpenAI logo identifies the service. Public announcements come from [Codex Reset](https://codex-reset.com/), a community site.

## Build and run

Use an Apple silicon Mac running macOS 14 or later, a Swift 6 toolchain, and a macOS SDK that includes `LightweightCodeRequirements`. The project has no third-party dependencies.

Review the scripts, then run these commands from the repository root.

```sh
./Scripts/test.sh
./Scripts/build.sh
open ".build/Reset Watch.app"
```

The build uses an ad hoc signature. For daily use, quit the test copy, move the app to `/Applications`, and open it there so macOS registers a single copy.

## Set up the widget and alerts

1. Right-click the desktop and choose **Edit Widgets**. Search for **Reset Watch** or **Codex Reset** and add the medium or large widget.
2. Click the circular arrow in the menu bar. Open **全部预告** (all announcements) to see or copy the full schedule with UTC offsets. Use **全站提醒** and **个人提醒** to set site-wide and personal alerts separately.
3. Choose **测试通知** (test notification) to check the banner. You can enable macOS notifications and launch at login independently. Keep the menu bar app running to receive alerts.

**Personal quota is optional.** Install the official ChatGPT or Codex app in `/Applications` and sign in to Codex to see your quota. Public announcements still work if Reset Watch cannot verify a bundled Codex CLI.

To hide the percentage and personal reset time on the widget, uncheck **在小组件显示个人额度**. The menu bar and personal alerts stay active. Check the desktop before sharing your screen because macOS may delay the refresh.

## Read the widget

| Label | Meaning |
| --- | --- |
| 预计最晚重置 | **Expected by.** The announcement gives an estimated deadline. The actual reset may be earlier or later. The widget removes this entry at the displayed time. |
| 预告时间 | **Scheduled time.** The announcement specifies a time for this reset. |
| 上次全站重置 | **Last site-wide reset.** The community feed reported this event. Check the personal quota returned by Codex for your own account. |
| 周额度剩余 | **Weekly quota remaining.** The widget prefers the weekly window and shows only limits reported for your account. It never assumes a five-hour limit. |
| 时间待定 | **Time to be announced.** An announcement has no usable time yet. It stays visible for up to 48 hours and clears when a reset is confirmed. |
| 缓存 | **Cached.** The data is old or a refresh failed. Check the menu bar for sync status. |

The bar shows how much quota remains. At 15% or below, it switches to a warning color. The percentage and bar remain readable in monochrome.

## Timing and refresh

- Times follow your Mac’s time zone. Notifications use the UTC offset in effect at each event, including across daylight saving changes.
- The first sync records the current schedule. Later alerts follow your settings. Personal reminders default to the reset time. You can also choose 30 minutes before the reset, or both.
- Reset Watch merges announcements for the same minute. If it cannot determine the date or time zone, it keeps the announcement and links to the source when available. It may miss a cancellation, a change announced in a separate post, or an unusually worded time.
- The menu bar app normally checks public data about every 75 seconds and periodically consults the public timeline. It checks personal quota about every 10 minutes, at expiry, and after a site-wide reset. It waits longer after failures and checks again when the Mac wakes.
- WidgetKit controls desktop refreshes. With the app closed, the widget can still try to fetch the next public reset. Reopen the app for the full schedule and personal reminders.

## Development

| Directory | Contents |
| --- | --- |
| [Sources/App](Sources/App) | Menu bar, notifications, optional desktop card, and widget snapshot updates |
| [Sources/Core](Sources/Core) | Schedule merging, time parsing, duplicate detection, and quota reads |
| [Sources/Shared](Sources/Shared) | Network policy, snapshot format, time formatting, and [colors](Sources/Shared/WatchColor.swift) |
| [Sources/Widget](Sources/Widget) | WidgetKit timelines, SwiftUI views, and monochrome support |
| [Tests](Tests) | Mock CLI, public data fixtures, time zones, permissions, networking, and UI tests |

Tests run offline without an account. They render `.build/preview0.png` through `.build/preview7.png`. The images above use previews 2 and 3. See [Security and privacy](SECURITY.md) for data flows, signing, and release guidance.
