<h1 align="center">oynky</h1>
<p align="center">Finds the apps that quietly eat your Mac. Watches, never kills: a detective, not a bouncer.</p>
<p align="center"><sub>unreleased · Swift · macOS · MIT</sub></p>
<p align="center"><a href="#features">Features</a> · <a href="#install">Install</a> · <a href="#usage">Usage</a> · <a href="#development">Development</a> · <a href="README.fr.md">Français</a></p>

## Features

Activity Monitor tells you how much. oynky tells you who, since when, and whether it is normal.

- **Busy in the background**: an app you have not brought to the front for 30 minutes that still keeps the CPU busy.
- **Memory that never comes back down**: an app whose memory went up hour after hour for 6 hours.
- **Flagged by macOS**: macOS writes its own reports when a process goes over its CPU, wakeup or disk-write limits, in a folder nobody reads. oynky reads it.
- **Installed recently**: the apps and background services added in the last 7 days, with what each one used since, and the processes it left running for good.
- **Names that mean something**: under each process, what it does, who made it and how it starts: `mediaanalysisd` is "Analyses photos and videos · Apple", a helper is "Google LLC · starts on its own". Programs with no author say where they come from instead: `node` is "mcp-pdf-server · signed on a Mac, no author · Homebrew · launched by Ghostty", an app is "downloaded with Zen", a tool is "in a temporary folder · from ~/workspace/oynky". Hover for when it runs and whether that is normal.
- **Battery cost**: each app's share of a full charge over the last 24 hours, and the minutes of battery it costs once the Mac has run on battery.
- **Notifications**: once a day at most per finding, only when something is new, all the new ones of a minute in one. "Ignore this app" silences an app for good (undo it in the panel). A click opens the panel.
- **Your week**: every Monday, the week before in a few lines: the third-party CPU against the week before, the apps behind it, newcomers, apps on the rise, installs and macOS reports. The panel shows the week so far.
- **A panel to read, not a list to decode**: third-party apps' CPU as one curve over the last hour, day or week (hover it for any minute), findings as cards, then the apps using the most CPU, energy or memory right now, each with its icon and its last hour drawn small. Helpers count with their app (Chrome's renderers are Chrome).
- **Quiet and light**: a feather in the menu bar, still and colorless while all is well, teal and slowly swaying when something is worth a look. About 0.1 % of one efficiency core, nothing to set up.
- **Read-only**: oynky reads what macOS already tracks. No root, no network, no helper; it never signals, slows down or kills anything. Every explanation comes from the Mac itself (signatures, launch services, manual pages) or from a short glossary written by hand.

**Not yet**: the app icon.

## Install

From source (needs the Xcode Command Line Tools, macOS 14 or later):

```sh
git clone https://github.com/te-o-o-o/oynky && cd oynky
./bundle.sh
cp -R .build/oynky.app /Applications/
open /Applications/oynky.app
```

Click the icon and pick **Open at Login** to start it with your session. macOS asks once whether oynky may send notifications.

## Usage

Click the feather: the curve, the findings, then the live view. While the panel is open it refreshes every 2 seconds; hover a card or a row for its details.

The same binary is a command line tool:

```sh
alias oynky=/Applications/oynky.app/Contents/MacOS/oynky
oynky top                    # the 15 apps that used the most CPU over 5 s
oynky top --sort energy      # or --sort memory
oynky top --interval 30 --limit 5
sudo oynky top               # include system daemons, which belong to other users
```

```
APP                                   CPU    ENERGY    MEMORY  PROCS
Zen                                 8.3 %      3 mW   7.52 GB     36
Ghostty                             4.6 %      4 mW  736.2 MB      1
Music                               2.9 %      2 mW  980.4 MB      1
```

CPU is a percentage of one core, like `top`: 250 % means two and a half cores busy.

The history lives in `~/Library/Application Support/oynky/`, one tab-separated file per day, 14 days kept.

## Development

```sh
swift test
swift run oynky              # the menu bar app
swift run oynky top          # the command
```

`OynkyCore` samples processes, keeps the history and holds the rules, with no UI; the `oynky` target is the menu bar app and the command, thin shells over it. Decisions and pitfalls are in [docs/notes.md](docs/notes.md).

## License

[MIT](LICENSE)
