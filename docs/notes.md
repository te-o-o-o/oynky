# Notes

## Decisions

- libproc only (`proc_listpids`, `proc_pid_rusage` v6, `proc_pidpath`): public, no entitlement, no private framework.
- CPU and energy are deltas between two snapshots: rusage counters are cumulative since launch, so a burst between two snapshots is still counted, only averaged.
- A process is the pair (pid, start time): a pid reused during the interval is a new process, counted from zero. Its path and app name are read once, then carried from snapshot to snapshot.
- Grouping by the outermost `.app` in the executable path: Chrome's helpers are nested `.app` bundles inside `Google Chrome.app`. Outside a bundle, the executable name.
- Energy is `ri_energy_nj`, not `ri_billed_energy`: the billed one only counts work billed through vouchers and read 0 for Zen at 6 % CPU.
- Memory is `ri_phys_footprint`, the figure Activity Monitor shows as Memory.
- Pace: every 5 s on mains, 15 s on battery, every 2 s while the panel is open, right away on wake and on memory pressure. Timers get 20 % tolerance so macOS can batch the wake-up. The history keeps one line per app per minute (CPU and energy averaged over the minute, memory at its peak), only for apps above 0.1 % CPU or 50 MB: about 5 MB a day (~50 apps a minute measured), ~66 MB for the 14 days kept.
- Rejected for the pace: Endpoint Security (Apple-granted entitlement, root system extension, Full Disk Access), powermetrics (root), DTrace (SIP), private APIs.
- "macOS's own process" means running from `/System/`, `/usr/`, `/bin/`, `/sbin/` or `/Library/Apple/`. Findings skip those: they are not what oynky hunts and nothing can be done about them.
- Background hog: third-party, ≥ 5 % CPU averaged over 30 minutes, not brought to the front in those 30 minutes, with at least 24 of the 30 minutes in the history (no verdict right after launch or wake).
- Memory climb: third-party, seen in each of the last 6 hours, the lowest point of each hour at least the one of the hour before, and +300 MB and +25 % overall.
- Installs: what landed in `/Applications`, `~/Applications`, `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons` in the last 7 days, dated by `addedToDirectoryDate` (when it landed in the folder, not when it was built). A launch plist is tied to the app owning its `Program`. The folders are watched (DispatchSource), no polling.
- macOS reports: the `.diag` files of `/Library/Logs/DiagnosticReports`, readable by admin users without root (group `_analyticsusers`). Only the first 4 KB are read. Dated by their `End time`: the file date changes when macOS moves files around. Event names seen: `disk writes`, `cpu usage`.

- Notifications: one per finding key (`hog:Zen`, `climb:Zen`, `report:Zen:disk writes`, `install:Zen`), at most once a day, the dates kept in UserDefaults (`told`), forgotten after 7 days. macOS reports only notify when less than a day old, so a first launch does not dig up the week. Installs notify once they leave processes running for over an hour. The new findings of one minute go out as one notification (thread `findings`); only a single-app one carries "Ignore this app". Ignored apps (UserDefaults `ignored`) are dropped where findings are made, so they neither ring, nor show as cards, nor sway the feather.
- Week: `week()` in the core averages third-party CPU over the measured minutes (a week mostly asleep compares fairly with a busy one, a week in progress with a whole one) and compares with the 7 days before: newcomers (≥ 1 % on average, unseen the week before), risers (doubled, +1 point at least). Sent once a week from Monday 9:00 (`weekTold`), skipped under an hour measured. The panel shows the week so far, cached 15 min since it reads up to 14 days of history.
- "In use" also covers what an app in use launched: `node` or a build started from the terminal you are typing in is not a background hog. Found because Claude Code, running in Ghostty, was flagged.
- Checked end to end: a test program at ~10 % CPU, never brought to the front, was flagged and notified after ~18 minutes (the 30-minute average crossed 5 %).
- Panel: the "Papaye" mockup, SwiftUI in an `NSPopover`, dark always. Swift Charts and SwiftUI ship with macOS: no dependency. The figure is third-party CPU now as a share of the whole Mac, divided by the core count (110 % of one core on 12 cores reads 9 %; the app rows keep Activity Monitor's per-core unit); hover the curve for any minute; the curve is third-party CPU per minute over 1 h, per 5 min over 24 h, per hour over 7 days, broken where minutes are missing (the Mac slept, or oynky was not running): a dashed grey line and a faint band bridge the hole, a lone measured bucket is a dot, and hovering the hole says so instead of a figure. Not drawn at 0: asleep is likely, not sure. Only findings that would notify become cards (four at most); old macOS reports and quiet installs fold into one "also this week" line.
- Menu bar glyph: the goose feather from the "Plumes" board, two states only: a template image while nothing is found, teal and swaying on a finding. The sway is a Core Animation layer on the status item button, so the image changes only when the state does.
- Battery: capacity is today's full charge (`BatteryData.FullChargeCapacity` × voltage), not the design capacity. An app's energy over 24 h is the sum of its minutes in the history. Minutes of battery use the Mac's usual draw on battery (`InstantAmperage` × voltage, averaged over the minutes on battery, kept in UserDefaults `draw`): no minutes until the Mac has run on battery.
- Energy figures checked: one performance core at full load reads 2.97 W from `ri_energy_nj`. Most apps show a few mW because they run on the efficiency cores.
- Explanations, all read from the Mac: the signer from the code signature (`SecStaticCode`, not validated: it names the author, it does not vouch for the code); "launched by" by walking up the parent processes to the first other `.app` (shells skipped, stops at launchd); "starts on its own" when a launch plist runs that program (~850 plists, ~40 ms, indexed once); the manual page's `.Nd` line; and `Glossary.swift`, written by hand for ~60 macOS processes, in English and French.
- Programs with no author: ad-hoc signatures (flag 0x2, what the linker and Homebrew produce) are told apart from no signature at all. Then: the script an interpreter runs (only its name, and only when it looks like a file or module name: a command line can hold tokens), where the binary lives (`Place`), its working folder, its creation date, and the quarantine tag (`com.apple.quarantine`: downloading app and date; the site comes from `QuarantineEventsV2`, read-only, when the app recorded it: Zen and Homebrew do not).
- A file named like a version (Claude Code's `2.1.306`) is named after argv[0] (`claude`), read only for such files.
- Parents: `PROC_PIDT_SHORTBSDINFO`, not `PROC_PIDTBSDINFO`: the full one is refused for root's processes, and root's `login` sits between a terminal and its shell, which broke "launched by Ghostty" and the in-use rule for terminal tools.
- Apple's code is told by its signature's issuer (`Apple Code Signing Certification Authority`): the leaf's name changed from "Software Signing" to "macOS Software Signing".

## Not handled yet

- "Launched by" names the first other app up the parents: MCP servers started by Claude Code in Ghostty read "launched by Ghostty", not "by claude".
- Launch agents outside any `.app` and not installed in the last 7 days are not tied back to their app.
- "In use" means brought to the front: an app playing a video in a window behind another one counts as background.
- Login items registered with `SMAppService` live inside their app and do not show up as installs; their processes still count towards the app.
- A process that lives less than one snapshot interval is not seen at all.
- Menu bar managers (Thaw, Bartender) query the status item through Accessibility all the time: that work lands in oynky's main thread and shows in its CPU (0.28 % at rest with Thaw running, 0.18 % before it).
- Manual page summaries are English only; the glossary covers the busiest macOS processes, not all of them.
- XPC services (WebKit pages, video decoders) are started by launchd for an app: the app that asked for them is not known without private APIs.
- Minutes of battery on a Mac that has never run on battery.
- The app icon (a keeper's logbook with a small lighthouse) is not drawn yet.

## Verified

| OS | Status |
|---|---|
| macOS 27.0.1 (arm64) | `oynky top` run as a user: ~370 processes read, ~180–240 of other users skipped; CPU in ns checked by a test (200 ms spin); the menu bar app runs from `oynky.app`, writes the history, uses 0.21 s of CPU over 2 min at rest (0.18 % of one core) and 50 MB of RAM; installs found: Thaw, AltTab (through its agent), copycopy; reports found: Zen, rustc, cargo (third-party) and Apple ones filtered out. Menu checked on a screenshot: explanations under each name (signers, "launched by Raycast", glossary and manual page lines). Battery capacity read (72 Wh); the usual draw on battery was measured overnight at 6.7 W. Not run with sudo, not run on Intel. |
| macOS 27.2.1 (arm64) | The panel and the feather checked on screenshots: curve over 1 h, 24 h and 7 days, hover, cards, rows with app icons, battery; the feather sways on a finding. The app uses 0.15 s of CPU over 2 min at rest with the feather swaying (0.13 % of one core), ~2.5 % while the panel is open when it refreshed every second; now every 2 s, not measured yet. WindowServer, measured with and without oynky over 2 × 90 s: no difference once the sway is capped at 15 frames a second. The still, colorless feather is not seen on screen yet: findings were active throughout. |

## Pitfalls

- `ri_user_time`, `ri_system_time` and `ri_proc_start_abstime` are mach ticks, not nanoseconds: 125/3 ns per tick on Apple Silicon, so forgetting `mach_timebase_info` reads 41× too low. On Intel the ratio is 1, which hides the bug.
- `proc_listpids` with a nil buffer returns a size in bytes, not a count of pids.
- `proc_pid_rusage` fails (EPERM) on other users' processes unless run as root: about a third of them on a desktop session.
- A background app runs on the efficiency cores: 2.5 ms of work measured on a performance core shows up as ~18 ms of CPU time there. Measure the bundled app (`ps -o time`), not a benchmark.
- Most of a snapshot's cost was `proc_pidpath` and the app name: reading them once per process halved the app's CPU at rest.
- macOS reports: the first 4 KB also hold other processes' `Path` and `Is First Party` lines, and Apple's own reports have no `Is First Party` line at all. Take the first `Path`, and decide Apple or not from it.
- Regex literals (`/…/`) need `-enable-bare-slash-regex` when compiling the core with `swiftc` directly; SwiftPM sets it.
- An animation on the status item runs at the display's rate (120 Hz on ProMotion) and the WindowServer redraws the menu bar each frame: +1 to 3 % of a core measured. `preferredFrameRateRange` at 15 brings it back to nothing measurable.
- A transient `NSPopover` closes on the mouse-down of the click on its own status item, then the button's action runs and opens it again: ignore the action for 0.3 s after a close.
- The Command Line Tools ship no SwiftUI macros plugin: `@State` does not compile. Keep view state in the `@Observable` model (its plugin, ObservationMacros, is there).
