# Security and privacy

**English** · [简体中文](SECURITY.zh-CN.md)

## Where your data goes

| Connection | What it shares |
| --- | --- |
| Menu bar app → community site | The app rotates public GET requests among `/api/forecast`, `/api/timeline`, and `/api/feed` on `https://codex-reset.com`. The widget uses only `/api/forecast` as a fallback. Neither sends account details, personal quota data, chats, or tokens to the site. The site can see your IP address and request headers. |
| Menu bar app → official Codex CLI | The app uses standard input and output to initialize the CLI and call `account/rateLimits/read`. The official client handles sign-in and communication with its service. Reset Watch does not read login files or chat history directly. |
| Menu bar app → widget | The app atomically replaces `~/Library/Application Support/ResetWatch/widget.json`. Permissions are `0700` for the directory and `0600` for the file. The summary includes public reset times, update timestamps, and the duration in minutes (when available), percentage remaining, and reset time for at most one quota window. The widget translates the label locally and can read older summaries with Chinese labels. Hiding your quota in the widget omits that window from future summaries. |
| You → browser or clipboard | Opening a source takes you to the community site or an announcement on `x.com` whose URL the app builds from a numeric post ID. Your browser’s privacy settings apply. Copying the schedule puts only public reset details and their source on the clipboard. |

## Network and CLI checks

Public requests use an ephemeral session, fixed endpoints, and the system’s TLS trust policy. The app and widget reject redirects and disable cookies, credential storage, and URL caching. Both check the declared response length and count the bytes received to enforce a 1 MiB limit.

Reset Watch looks for the CLI only at specific locations inside the official ChatGPT and Codex apps in `/Applications`. It neither searches `PATH` nor follows symbolic links. Before launch, it checks the Apple signing chain, team ID, and signing identifier. On macOS 14.4 and later, it also requires the launched executable to match the verified CodeDirectory hash. If no CLI passes these checks, the quota query stops. Older readings may remain visible.

## Local storage and permissions

- The menu bar app launches the local CLI and runs outside the App Sandbox. The WidgetKit extension runs in the sandbox. Its additional entitlements allow outbound network requests and read-only access to the single summary file above. That file exception does not grant access to the app’s preferences. Gallery previews use sample data.
- The app checks Tibo’s public posts from `/api/feed` in memory. For a matching announcement it caches only the numeric post ID and publication time. It discards the text. Opening the original post in your browser is optional.
- The app stores sync results, reminder deduplication records, settings, and the eight most recent reminders in local preferences. The extension caches the latest public timestamps. Reset Watch does not separately encrypt the summary or preferences. Other apps running as your user may be able to read them.
- macOS may cache desktop snapshots and notifications. Hiding your quota in the widget leaves earlier reminders and the optional standalone desktop card unchanged.
- Reset Watch requires no administrator privileges, Accessibility, Screen Recording, or Full Disk Access. Launch at login and system notifications are optional. Keep macOS security checks enabled.

## Development and distribution

1. Review the build scripts and test fixtures. Run `./Scripts/test.sh` offline, then run `./Scripts/build.sh`. Neither script downloads tools or dependencies.
2. Check the local build with `codesign --verify --deep --strict ".build/Reset Watch.app"`. The ad hoc signature does not establish the publisher’s identity. The project ships without a developer certificate, distribution signature, or Apple notarization.
3. Before committing, review `git diff --cached --check`, `git diff --cached`, and `git ls-files`. Use sample data for screenshots. Keep real summaries, account files, logs, personal screenshots, keys, certificates, and app bundles out of Git.
4. Before public distribution, review the temporary sandbox exception, distribution signing, App Group sharing, and notarization. Check the licenses and permissions for both the source code and the icons.

## Reporting a security issue

Use a private channel provided by the maintainer. Include the affected version, sanitized steps to reproduce the issue, and its impact if available. Keep credentials, actual quota readings, home directory paths, and complete diagnostic logs out of public issues.

[Back to the README](README.md)
