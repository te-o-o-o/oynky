# Changelog

## 0.1.1 (2026-12-27)

### Added

- The version of oynky at the bottom of the panel, next to its name.

## 0.1.0 (2026-12-27)

### Added

- A panel instead of the plain menu: how many apps to watch and third-party CPU as a curve over 1 hour, 24 hours or 7 days (hover it for any minute), then each finding, what runs all the time out of sight, the busiest apps, the week and the battery, on lines that unfold. A finding's curve turns vermilion where the trouble began. Light or dark, like the system.
- An unfolded app lists its processes by what they run, with their memory, start time, folder and PIDs, and says when the program that started them has quit and left them behind.
- Processes left behind: the ones whose program quit without closing them, with a button to stop them, after a confirmation. Nothing else can be stopped from oynky, and nothing is without your click.
- One notification for all the new findings of a minute, and "Ignore this app" to silence an app (undo it in the panel).
- Your week, every Monday: the third-party CPU against the week before, the apps behind it, newcomers, apps on the rise, installs and macOS reports; the panel shows the week so far.
- Three bars in the menu bar: colorless and level while all is well, vermilion and rising when something is worth a look.
- `oynky --demo` shows the panel with sample data.
- Under each process: what it does, who signed it and how it starts (launched by an app, or on its own), with when it runs and whether that is normal for macOS's usual suspects.
- Programs with no author say where they come from: the script an interpreter runs, where the program lives (Homebrew, npm, a build or temporary folder), the folder it was started from, and the app that downloaded it.
- Claude Code shows up as `claude`, all versions together, instead of its version number.
- Each app's share of a battery charge over the last 24 hours, and the minutes of battery it costs.
- Notifications for new findings, at most once a day each; a click opens the panel.
- Menu bar app: the apps using the most CPU, energy and memory right now and over the last hour, refreshed every 2 seconds while the panel is open.
- Apps that keep the CPU busy in the background, while you are not using them.
- Apps whose memory keeps growing for hours without coming back down.
- The resource reports macOS writes itself (CPU, wakeups, disk writes), for third-party apps.
- Apps and background services installed in the last 7 days, with what they used since.
- Fourteen days of history, one small file per day.
- `oynky top` ranks apps by CPU, energy or memory over an interval, helpers counted with their app.
