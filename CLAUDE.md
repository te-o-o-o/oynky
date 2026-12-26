# oynky

Finds the apps that quietly use too much CPU, energy or memory on macOS: who, since when, and whether it is normal. It observes: it never signals a process on its own. One exception, asked for by the user: `stop(_:)` in `Leftover.swift` sends SIGTERM to processes left behind, on a confirmed click only. macOS only, Swift, no dependencies.
This project is outside the global stack table on purpose (macOS-only, Swift, like wrkspaces).

| Target | Role | Rule |
|---|---|---|
| `OynkyCore` | libproc snapshots, per-app usage, `Monitor` (any pace in, live view + one history line per minute out), `History` (daily files), findings rules, `week()` (a week against the one before), installs, macOS reports | no AppKit, no UI; rules are pure functions over records, unit-tested |
| `oynky` | one binary: no argument starts the menu bar app (`MenuBar.swift`: pace, events, findings; `Panel.swift`: the SwiftUI panel; `Theme.swift`: its colors; `Glyph.swift`: the menu bar glyph; `Demo.swift`: the panel over sample data), `oynky top` is the command (`Command.swift`) | thin shells: AppKit, SwiftUI and output only, anything both need goes into the core |

## Commands

- `swift build`, `swift test`, `swift run oynky` (app), `swift run oynky top` (command)
- `swift run oynky --demo`: the panel with sample data, nothing measured or written; `-open week` (or `battery`, `Docker`, `climb:Zen`) unfolds a line, `-NSRequiresAquaSystemAppearance YES` forces the light look
- Never run a second oynky next to the installed one: both write the same history. `CFFIXED_USER_HOME=<folder> .build/debug/oynky` gives it a home of its own
- `./bundle.sh`: universal release build packed as `.build/oynky.app` (ad-hoc signed, `LSUIElement`); its `VERSION` is the one version
- Release: bump `VERSION` in `bundle.sh` and the README badges → date the CHANGELOG section → `chore: release X.Y.Z` → push, wait for a green CI when GitHub has a macOS runner → `./release.sh` (tests, app, signature by `../macseal-builder`, `.dmg` and `.zip`, tag, GitHub release); `./release.sh --dry-run` publishes nothing
- Only Command Line Tools here (no Xcode): tests use Swift Testing, not XCTest.
- Measure the app at rest: `ps -o time= -p $(pgrep -f oynky.app/Contents/MacOS/oynky)` twice, 2 minutes apart.

## Traps

- rusage times (CPU, start time) are mach ticks (125/3 ns on Apple Silicon): always go through `timebase`. `cpuTimeIsInNanoseconds` guards it.
- Energy is `ri_energy_nj` (rusage v6); `ri_billed_energy` is 0 for most apps.
- Without root, `proc_pid_rusage` fails on other users' processes (~1/3 of them): counted in `Snapshot.unreadable`, never an error.
- Pass the previous snapshot to `snapshot(after:)`: re-reading every path and app name doubled the CPU at rest.
- Animations on the status item: cap `preferredFrameRateRange` (15), or the WindowServer redraws the menu bar at 120 Hz.
- A `.transient` popover ignores clicks in other apps unless oynky is the active app, which macOS may refuse: `PanelPopover` watches them itself while open.
- `NSApp.activate()` may be refused to a menu bar app, and the first click in the panel is then lost: keep `activate(ignoringOtherApps: true)` in `show(from:)`. `swift run oynky --demo` shows it: one click must open the settings menu.
- No `@State` (no SwiftUI macros plugin in the Command Line Tools): view state lives in `PanelModel`.
- Never set the status item's image when it has not changed: menu bar managers (Thaw) re-query it through Accessibility each time, and that work is billed to oynky.
- The app runs on efficiency cores: benchmarks on the command line read ~7× lower than the real cost. Measure the bundled app.
- `#expect`/`#require` cannot call `mutating` methods (`monitor.add`): store the result first.
- `swift test` sometimes fails with "plugin for module 'TestingMacros' not found" (Command Line Tools bug, random): just rerun.
- Test fixtures (`Tests/OynkyCoreTests/Fixtures`) are trimmed by hand: never commit a raw `.diag`, it holds the Mac's identifiers.
- Read parents with `PROC_PIDT_SHORTBSDINFO` (`parent(of:)`): `PROC_PIDTBSDINFO` is refused for root's processes, such as the `login` between a terminal and its shell.
- Never display a command line: only `script(_:)`'s name, which rejects anything that could be a token.
- Apple's code is told by its signature's issuer, not the leaf's name (it changed between macOS versions).
- Notifications and Open at Login need the bundled app: both are skipped under `swift run`.
- History lines have 7 tab-separated fields; a line that does not parse is skipped, so changing the format silently drops old lines.

## Rules

- Keep `README.md` and `README.fr.md`, `docs/notes.md` and `docs/notes.fr.md` in sync, in the same change.
- Panel text goes through `tr(english, french)`. Glossary entries (`Glossary.swift`) always come in both languages; only write what is sure, keep a doubtful one out.
- The panel follows the "Verdict" mockup in the system's greys plus sage for the measure and vermilion for alerts (`Theme.swift`, light and dark), nearly solid and without an arrow, like the other menu bar panels: the whole state at a glance first (apps to watch, the third-party figure and curve), details unfold one at a time, vermilion only for what is worth a look. CPU in the panel is always a share of the Mac (`share(_:)`). The menu bar glyph is a square slot with exactly two states: colorless with level bars, or vermilion with rising bars on a finding. No mascot.
- Commits: one line, Conventional Commits, no body, no trailer.
