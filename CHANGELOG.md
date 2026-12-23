# Changelog

## Unreleased

### Added

- A panel instead of the plain menu: third-party CPU as a curve over 1 hour, 24 hours or 7 days (hover it for any minute), findings as cards, each app with its icon and its last hour drawn small, the battery share as a bar.
- One notification for all the new findings of a minute, and "Ignore this app" to silence an app (undo it in the panel).
- Your week, every Monday: the third-party CPU against the week before, the apps behind it, newcomers, apps on the rise, installs and macOS reports; the panel shows the week so far.
- A feather in the menu bar: still and colorless while all is well, teal and slowly swaying when something is worth a look.
- Under each process: what it does, who signed it and how it starts (launched by an app, or on its own), with when it runs and whether that is normal for macOS's usual suspects.
- Programs with no author say where they come from: the script an interpreter runs, where the program lives (Homebrew, npm, a build or temporary folder), the folder it was started from, and the app that downloaded it.
- Claude Code shows up as `claude`, all versions together, instead of its version number.
- Each app's share of a battery charge over the last 24 hours, and the minutes of battery it costs.
- Notifications for new findings, at most once a day each; a click opens the menu.
- Menu bar app: the apps using the most CPU, energy and memory right now and over the last hour, refreshed every second while the menu is open.
- Apps that keep the CPU busy in the background, while you are not using them.
- Apps whose memory keeps growing for hours without coming back down.
- The resource reports macOS writes itself (CPU, wakeups, disk writes), for third-party apps.
- Apps and background services installed in the last 7 days, with what they used since.
- Fourteen days of history, one small file per day.
- `oynky top` ranks apps by CPU, energy or memory over an interval, helpers counted with their app.
