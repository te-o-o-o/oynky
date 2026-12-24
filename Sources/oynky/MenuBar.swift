import AppKit
import IOKit.ps
import OynkyCore
import ServiceManagement
import SwiftUI

// ponytail: inline English/French pairs; move to Localizable.strings once they outgrow a handful.
let french = Locale.preferredLanguages.first?.hasPrefix("fr") == true
func tr(_ english: String, _ frenchText: String) -> String { french ? frenchText : english }

@MainActor
final class MenuBar: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let item = NSStatusBar.system.statusItem(withLength: Glyph.slot)
    let popover = PanelPopover()
    let panel = PanelModel()
    let history = History(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "oynky"))
    var monitor = Monitor()
    var timer: Timer?
    var panelOpen = false
    var closedAt = Date.distantPast
    var alerting: Bool?
    var sources: [any DispatchSourceProtocol] = []

    /// The last 6 hours of history, kept in memory for the rules that run every minute.
    var recent: [Record] = []
    /// When each app was last brought to the front: what "in use" means.
    var front: [String: Date] = [:]
    var hogs: [AppUsage] = []
    var climbs: [Climb] = []
    var installed: [Install] = []
    var flagged: [Report] = []
    var sinceInstall: [String: AppUsage] = [:]
    var battery = Battery.read()
    /// The last 24 hours of history, read when the panel opens: the battery share and the 24 h curve.
    var lastDay: [Record] = []
    /// Watt-hours per app over the last 24 hours.
    var day: [String: Double] = [:]
    static let drawKey = "draw"
    /// For the grey line under each name: each app's live processes, the app that launched it, the services index.
    var groups: [String: [Proc]] = [:]
    var launchedBy: [String: String] = [:]
    /// What runs all the time out of sight, read when the panel opens.
    var background: [String] = []
    /// What programs left behind, by app, read when the panel opens and after a clean-up.
    var left: [String: [Leftover]] = [:]
    var services: [String: String] = [:]
    var explained: [String: (line: String?, tip: String?, live: Bool)] = [:]
    var icons: [String: NSImage?] = [:]
    /// Apps the user asked to ignore: dropped from every finding, so they neither ring nor color the glyph.
    var ignored = Set(UserDefaults.standard.stringArray(forKey: MenuBar.ignoredKey) ?? [])
    static let ignoredKey = "ignored"
    /// The week in progress, for the panel: it reads up to 14 days of history, so not on every open.
    var weekCache: (at: Date, text: (share: String, lines: [String]))?

    static let window: TimeInterval = 6 * 3600
    static let week: TimeInterval = 7 * 86400

    static func run() {
        let app = NSApplication.shared
        let bar = MenuBar()
        app.delegate = bar  // weak: the local keeps it alive for as long as run() runs
        app.setActivationPolicy(.accessory)  // no Dock icon, even under `swift run`
        withExtendedLifetime(bar) { app.run() }
    }

    func applicationDidFinishLaunching(_: Notification) {
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.setAccessibilityLabel("oynky")

        popover.delegate = self
        popover.hold(panel)
        panel.changeOpen = { [weak self] id in self?.panel.open = id; self?.panel.confirming = nil; self?.drawOpen() }
        panel.changeSpan = { [weak self] span in self?.panel.span = span; self?.drawCurve() }
        panel.changeSort = { [weak self] sort in self?.panel.sort = sort; self?.render() }
        panel.toggleOpenAtLogin = { [weak self] in self?.toggleOpenAtLogin() }
        panel.ignore = { [weak self] app in self?.setIgnored(app, true) }
        panel.unignore = { [weak self] app in self?.setIgnored(app, false) }
        panel.clean = { [weak self] app in self?.clean(app) }

        recent = history.records(since: Date(timeIntervalSinceNow: -Self.window))
        if let path = NSWorkspace.shared.frontmostApplication?.executableURL?.path { front[appName(path: path)] = Date() }

        // Events only trigger work now; the next tick is scheduled from there.
        let events = NSWorkspace.shared.notificationCenter
        events.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        events.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let path = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.executableURL?.path
            MainActor.assumeIsolated { if let path { self?.front[appName(path: path)] = Date() } }
        }
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.sample() } }
        pressure.resume()
        sources.append(pressure)
        for (folder, _) in installPlaces { watch(folder) }
        watch(reportsFolder)

        setUpNotifications()
        readClues()
        judge()
        sample()
    }

    func sample() {
        if let minute = monitor.add(snapshot(after: monitor.last)) {
            let now = Date()
            do { try history.append(minute, at: now) } catch { NSLog("oynky: history: \(error)") }
            let kept = minute.filter(History.worthKeeping).map { Record(time: now, app: $0) }
            recent = recent.filter { $0.time > now - Self.window } + kept
            if panelOpen {
                lastDay = lastDay.filter { $0.time > now - 86400 } + kept
            }
            judge()
            if panelOpen { drawCurve(); drawOpen() }
            readBattery()
        }
        if panelOpen { render() }
        schedule()
    }

    /// Every 2 s while the panel is open (every second cost ~2.5 % of a core), every 5 s on mains power, every 15 s on battery.
    func schedule() {
        timer?.invalidate()
        let interval: TimeInterval = panelOpen ? 2 : onBattery() ? 15 : 5
        let next = Timer(timeInterval: interval, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        next.tolerance = interval / 5  // lets macOS wake us together with other timers
        RunLoop.main.add(next, forMode: .common)  // .common: keeps firing while the panel tracks the mouse
        timer = next
    }

    func onBattery() -> Bool {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey
    }

    // MARK: findings

    /// A folder gaining or losing an entry re-reads installs and reports. A missing folder
    /// (no ~/Applications) or one we may not read is simply not watched.
    func watch(_ folder: URL) {
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.readClues() } }
        source.setCancelHandler { close(fd) }
        source.resume()
        sources.append(source)
    }

    func readClues() {
        let since = Date(timeIntervalSinceNow: -Self.week)
        installed = installs(since: since)
        // Newest first: keep the latest report of each app and kind, macOS repeats them.
        var seen = Set<String>()
        flagged = reports(since: since).filter { !$0.apple && !ignored.contains($0.name) && seen.insert($0.name + "\t" + $0.event).inserted }
        installed.removeAll { ignored.contains($0.name) }
        updateIcon()
        tell()
    }

    func judge() {
        let now = Date()
        var inUse = Set(front.filter { $0.value > now - 30 * 60 }.keys)
        if let path = NSWorkspace.shared.frontmostApplication?.executableURL?.path { inUse.insert(appName(path: path)) }
        // What an app in use launched is in use too: a build or `node` running in the terminal you are typing in.
        if let last = monitor.last { inUse.formUnion(launchers(in: last).filter { inUse.contains($0.value) }.keys) }
        hogs = backgroundHogs(recent, inUse: inUse, now: now).filter { !ignored.contains($0.name) }
        climbs = memoryClimbs(recent, now: now).filter { !ignored.contains($0.name) }
        updateIcon()
        tell()
    }

    /// Every finding, worded once for both the panel and the notifications. `notify` is false
    /// for what the panel lists but must not ring: old macOS reports, installs that left nothing running.
    /// `detailed` adds what the app is: the panel only, as it reads signatures.
    func findings(detailed: Bool = true) -> [(finding: PanelModel.Finding, notify: Bool)] {
        let now = Date()
        // Sentences first, then what the app is.
        let why = { (name: String, lines: [String?]) -> String? in
            guard detailed else { return nil }
            let all = (lines + [self.explain(name).line]).compactMap { $0 }
            return all.isEmpty ? nil : all.joined(separator: "\n")
        }
        var list: [(PanelModel.Finding, Bool)] = []
        for app in ranked(hogs, by: .cpu) {
            let body = tr("\(share(app.cpu)) of the Mac on average for 30 minutes, while you were not using it.",
                          "\(share(app.cpu)) du Mac en moyenne depuis 30 minutes, sans que vous l'utilisiez.")
            list.append((.init(id: "hog:\(app.name)", app: app.name, kind: .hog,
                               title: tr("\(app.name) is busy in the background", "\(app.name) travaille en arrière-plan"),
                               detail: tr("\(share(app.cpu)) of the Mac for 30 min, not in use", "\(share(app.cpu)) du Mac depuis 30 min, hors utilisation"),
                               tip: body,
                               why: why(app.name, [tr("That is \(percent(app.cpu)) of one core.", "Soit \(percent(app.cpu)) d'un cœur.")])), true))
        }
        for climb in climbs {
            list.append((.init(id: "climb:\(climb.name)", app: climb.name, kind: .climb,
                               title: tr("\(climb.name)'s memory keeps growing", "La mémoire de \(climb.name) ne redescend pas"),
                               detail: tr("\(bytes(climb.from)) → \(bytes(climb.to)) in 6 h", "\(bytes(climb.from)) → \(bytes(climb.to)) en 6 h"),
                               tip: tr("From \(bytes(climb.from)) to \(bytes(climb.to)) in 6 hours, never coming back down.",
                                       "De \(bytes(climb.from)) à \(bytes(climb.to)) en 6 heures, sans jamais redescendre."),
                               why: why(climb.name, [])), true))
        }
        for report in flagged {
            list.append((.init(id: "report:\(report.name):\(report.event)", app: report.name, kind: .report,
                               title: tr("macOS flagged \(report.name)", "macOS a signalé \(report.name)"),
                               detail: event(report.event) + " · " + ago(report.date),
                               tip: report.detail, why: why(report.name, [report.detail])), report.date > now - 86400))  // a first launch must not dig up the whole week
        }
        for install in installed {
            let use = sinceInstall[install.name]
            let running = monitor.last.map { longLived($0, app: install.name) } ?? 0
            var detail = tr("Installed", "Installée") + " " + ago(install.added)
            if let use { detail += " · " + share(use.cpu) + tr(" of the Mac", " du Mac") }
            let more = [
                install.kind == .daemon ? tr("Runs as root: not measured.", "Tourne en root : non mesurée.") : nil,
                running == 0 ? nil : running == 1 ? tr("1 process running for over an hour.", "1 processus actif depuis plus d'une heure.")
                    : tr("\(running) processes running for over an hour.", "\(running) processus actifs depuis plus d'une heure."),
            ].compactMap { $0 }
            let finding = PanelModel.Finding(id: "install:\(install.name)", app: install.name, kind: .install,
                                             title: running > 0 ? tr("\(install.name) keeps running", "\(install.name) tourne en permanence") : install.name,
                                             detail: detail, tip: ([detail + "."] + more).joined(separator: " "))
            list.append((finding, running > 0))
        }
        return list
    }

    func setIgnored(_ app: String, _ on: Bool) {
        if on { ignored.insert(app) } else { ignored.remove(app) }
        UserDefaults.standard.set(ignored.sorted(), forKey: Self.ignoredKey)
        readClues()
        judge()
        if panelOpen { render() }
    }

    // MARK: week

    /// Monday 00:00 (or the locale's first day) of the week holding `date`.
    func weekStart(_ date: Date) -> Date {
        Calendar.current.dateInterval(of: .weekOfYear, for: date)!.start
    }

    /// The week from `from` to `to` in words, for the panel and the Monday notification.
    /// CPU as a share of the whole Mac, like the panel's figure; apps as a share of the third-party total.
    func describe(from: Date, to: Date) -> (share: String, lines: [String])? {
        let w = OynkyCore.week(history.records(since: from - Self.week), from: from, to: to)
        guard w.minutes >= 60 else { return nil }  // an hour at least, or the averages mean nothing
        var lines = [tr("Third-party apps: \(share(w.cpu)) of the Mac on average", "Apps tierces : \(share(w.cpu)) du Mac en moyenne")
            + (w.previous.map { tr(" (week before: \(share($0)))", " (semaine d'avant : \(share($0)))") } ?? "")]
        if !w.top.isEmpty {
            lines.append(w.top.map { "\($0.name) \(Int(($0.share * 100).rounded())) %" }.joined(separator: " · "))
        }
        var changes: [String] = []
        if !w.newcomers.isEmpty { changes.append(tr("New: ", "Nouvelles : ") + w.newcomers.prefix(3).joined(separator: ", ")) }
        if !w.risers.isEmpty {
            changes.append(tr("Up: ", "En hausse : ") + w.risers.prefix(3).map { "\($0.name) ×\(Int(($0.after / $0.before).rounded()))" }.joined(separator: ", "))
        }
        if !changes.isEmpty { lines.append(changes.joined(separator: " · ")) }
        let installs = installed.filter { $0.added >= from && $0.added < to }.count
        let reports = flagged.filter { $0.date >= from && $0.date < to }.count
        let events = [installs == 0 ? nil : installs == 1 ? tr("1 install", "1 installation") : tr("\(installs) installs", "\(installs) installations"),
                      reports == 0 ? nil : reports == 1 ? tr("1 macOS report", "1 rapport de macOS") : tr("\(reports) macOS reports", "\(reports) rapports de macOS")]
            .compactMap { $0 }
        if !events.isEmpty { lines.append(events.joined(separator: " · ")) }
        return (share(w.cpu), lines)
    }

    /// Two states only: still and colorless while nothing is found, vermilion on a finding.
    func updateIcon() {
        let fresh = flagged.contains { $0.date > Date(timeIntervalSinceNow: -86400) }
        let alert = !hogs.isEmpty || !climbs.isEmpty || fresh
        // Only on a change: every new image makes menu bar managers (Thaw, Bartender) query the item again.
        guard alert != alerting, let button = item.button else { return }
        alerting = alert
        button.image = Glyph.image(alert: alert)
        button.toolTip = alert ? tr("oynky: something is worth a look", "oynky : quelque chose mérite un coup d'œil") : "oynky"
    }

    /// The Mac's usual draw on battery, averaged over the minutes it ran on battery: what turns
    /// an app's watt-hours into minutes of battery.
    func readBattery() {
        battery = Battery.read()
        guard let draw = battery?.draw else { return }
        let usual = UserDefaults.standard.object(forKey: Self.drawKey) as? Double
        UserDefaults.standard.set(usual.map { $0 * 0.95 + draw * 0.05 } ?? draw, forKey: Self.drawKey)
    }

    // MARK: panel

    @objc func togglePanel() {
        // A transient popover closes on the mouse-down of the very click that then reaches here:
        // without this, a click on the icon to close the panel would open it again.
        guard !popover.isShown, Date().timeIntervalSince(closedAt) > 0.3 else {
            popover.performClose(nil)
            return
        }
        guard let button = item.button else { return }
        prepare()
        popover.show(from: button)
    }

    func prepare() {
        panelOpen = true
        let now = Date()
        // ponytail: reads up to 7 days of history on each open; cache it if opening ever feels slow.
        let records = history.records(since: min(now - 86400, installed.map(\.added).min() ?? now))
        lastDay = records.filter { $0.time > now - 86400 }
        day = energy(lastDay)
        sinceInstall = [:]
        for install in installed {
            sinceInstall[install.name] = summary(records.filter { $0.time >= install.added }).first { $0.name == install.name }
        }
        if let last = monitor.last {
            groups = Dictionary(grouping: last.procs, by: \.app)
            launchedBy = launchers(in: last)
            // An app with a Dock icon is in sight; so is oynky, once its panel is open.
            let visible = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular || $0 == .current }
                .compactMap { $0.executableURL.map { appName(path: $0.path) } }
            background = alwaysRunning(last, visible: Set(visible), launched: Set(launchedBy.keys))
            left = Dictionary(grouping: leftovers(last), by: \.proc.app)
        }
        panel.allRunning = false
        panel.confirming = nil
        panel.cleaned = nil
        if services.isEmpty { services = launchServices() }  // ~40 ms for ~850 plists, once
        if weekCache.map({ now.timeIntervalSince($0.at) > 15 * 60 }) ?? true {
            weekCache = describe(from: weekStart(now), to: now + 1).map { (now, $0) }
        }
        render()
        panel.open = nil  // the whole at a glance first
        drawCurve()
        drawOpen()
        schedule()
    }

    func popoverDidClose(_: Notification) {
        closedAt = Date()
        panelOpen = false
        lastDay = []
        schedule()
    }

    /// The curve behind the unfolded line, and only that one.
    func drawOpen() {
        panel.detail = panel.open.flatMap(detail)
        panel.parts = panel.open.map(parts) ?? []
    }

    /// Asks an app's leftovers to quit, then looks at what is still there: some take their time, some refuse.
    func clean(_ app: String) {
        let asked = stop(left[app] ?? [])
        panel.confirming = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            let now = snapshot(after: monitor.last)
            left = Dictionary(grouping: leftovers(now), by: \.proc.app)
            groups = Dictionary(grouping: now.procs, by: \.app)
            background.removeAll { groups[$0] == nil }
            let alive = Set(now.procs.map(\.pid))
            let stopped = asked.filter { !alive.contains($0) }.count
            panel.cleaned = (stopped == 1 ? tr("1 process stopped.", "1 processus arrêté.") : tr("\(stopped) processes stopped.", "\(stopped) processus arrêtés."))
                + (stopped < asked.count ? tr(" \(asked.count - stopped) did not quit.", " \(asked.count - stopped) n'ont pas quitté.") : "")
            render()
            drawOpen()
        }
    }

    /// The processes behind an unfolded app, or behind the app of a finding. Empty when there is
    /// nothing to add: one process that carries the app's name.
    func parts(_ id: String) -> [PanelModel.Group] {
        if id.hasPrefix("left:") { return OynkyCore.parts((left[appOf(id)] ?? []).map(\.proc)).prefix(4).map(group) }
        let name = panel.findings.first { $0.id == id }?.app ?? appOf(id)
        let procs = monitor.last?.procs.filter { $0.app == name } ?? []
        let all = OynkyCore.parts(procs)
        if procs.count == 1, case .named(let only) = all[0].kind, only.lowercased() == name.lowercased() { return [] }
        // ponytail: the four biggest; a browser has more kinds of helpers than anyone reads.
        return all.prefix(4).map(group)
    }

    /// "running:Stats" → "Stats"; a row's id is its app's name already.
    func appOf(_ id: String) -> String { id.replacing(/^(running|left):/, with: "") }

    func detail(_ id: String) -> PanelModel.Detail? {
        if id.hasPrefix("left:") { return nil }
        let now = Date()
        let clock = { (date: Date) in date.formatted(date: .omitted, time: .shortened) }
        if let climb = climbs.first(where: { "climb:\($0.name)" == id }) {
            let start = now - Self.window
            return .init(points: memoryCurve(recent, app: climb.name, since: start, now: now, bucket: 900), start: start,
                         alertFrom: .distantPast, floor: 0, left: "\(clock(start)) · \(bytes(climb.from))", right: "\(clock(now)) · \(bytes(climb.to))",
                         label: tr("\(climb.name)'s memory over 6 hours", "Mémoire de \(climb.name) sur 6 heures"))
        }
        let hog = hogs.first { "hog:\($0.name)" == id || $0.name == id }
        // An app's id is its name; a report has no curve.
        let app = appOf(id)
        guard let name = hog?.name ?? (recent.contains { $0.app.name == app } ? app : nil) else { return nil }
        let start = now - 3600
        let points = appCurve(recent, app: name, since: start, now: now)
        let since = hog == nil ? nil : onset(points)
        return .init(points: points, start: start, alertFrom: hog == nil ? nil : since ?? .distantPast, floor: 5,
                     left: clock(start), middle: since.map { tr("since \(clock($0))", "depuis \(clock($0))") }, right: clock(now),
                     label: tr("\(name)'s CPU over the last hour", "CPU de \(name) sur la dernière heure"))
    }

    func drawCurve() {
        let now = Date()
        switch panel.span {
        case .hour: panel.curve = thirdPartyCurve(recent, since: now - 3600, now: now)
        case .day: panel.curve = thirdPartyCurve(lastDay, since: now - 86400, now: now, bucket: 300)
        // ponytail: reads the week's files on each click; keep them in memory if it ever feels slow.
        case .week: panel.curve = thirdPartyCurve(history.records(since: now - Self.week), since: now - Self.week, now: now, bucket: 3600)
        }
    }

    func render() {
        panel.now = monitor.last == nil || monitor.live.isEmpty ? nil : monitor.live.filter { !$0.apple }.map(\.cpu).reduce(0, +)
        let list = findings()
        // The same rule as the glyph: an install that keeps running is news, not a problem. It gets a section of its own.
        let watched = { (item: (finding: PanelModel.Finding, notify: Bool)) in item.notify && item.finding.kind != .install }
        panel.findings = list.filter(watched).map(\.finding)
        let live = Dictionary(monitor.live.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let memory = { (name: String) in live[name]?.memory ?? (self.groups[name] ?? []).map(\.memory).reduce(0, +) }
        panel.leftovers = left.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map { app, all in
            .init(id: "left:\(app)", app: app, kind: .left, title: app, detail: tr("\(all.count) process\(all.count == 1 ? "" : "es")", "\(all.count) processus") + " · " + bytes(all.map(\.proc.memory).reduce(0, +)),
                  tip: "", icon: icon(app))
        }
        // Said once: an app that is nothing but leftovers is listed above.
        panel.running = background.filter { !ignored.contains($0) && (left[$0]?.count ?? 0) < (groups[$0]?.count ?? 0) }.sorted { memory($0) > memory($1) }.map { name in
            let lines = [
                installed.first { $0.name == name }.map { tr("Installed ", "Installée ") + ago($0.added) },
                explain(name).line,
            ].compactMap { $0 }
            return .init(id: "running:\(name)", app: name, kind: .install, title: name,
                         detail: bytes(memory(name)) + (live[name].map { " · " + share($0.cpu) + tr(" of the Mac", " du Mac") } ?? ""),
                         tip: "", why: lines.isEmpty ? nil : lines.joined(separator: "\n"), icon: icon(name))
        }
        // ponytail: the first six; a busier week needs a screen of its own.
        panel.quiet = list.filter { !watched($0) && !background.contains($0.finding.app) }.prefix(6).map { "\($0.finding.title) · \($0.finding.detail)" }
        panel.ignored = ignored.sorted()
        panel.week = weekCache?.text
        panel.rows = ranked(monitor.live, by: panel.sort).prefix(5).map { app in
            let about = explain(app.name)
            return PanelModel.Row(name: app.name, about: about.line, tip: about.tip, value: figure(app, by: panel.sort), icon: icon(app.name))
        }
        if let battery {
            let shares = day.mapValues { $0 / battery.capacity }.sorted { $0.value > $1.value }
            var slices = shares.prefix(3).map { PanelModel.Slice(name: $0.key, share: $0.value) }
            let others = shares.dropFirst(3).map(\.value).reduce(0, +)
            if others > 0 { slices.append(.init(name: tr("others", "autres"), share: others)) }
            panel.slices = slices
            let draw = UserDefaults.standard.object(forKey: Self.drawKey) as? Double
            panel.batteryMinutes = draw.map { minutes(day.values.reduce(0, +) / $0) }
            panel.batteryTip = draw.map { tr("Minutes at the Mac's usual draw on battery, \(String(format: "%.1f", $0)) W.",
                                             "Minutes au rythme habituel du Mac sur batterie, \(String(format: "%.1f", $0)) W.") }
                ?? tr("Minutes appear once the Mac has run on battery.", "Les minutes apparaissent quand le Mac a tourné sur batterie.")
        }
        panel.openAtLogin = Bundle.main.bundleIdentifier == nil ? nil : SMAppService.mainApp.status == .enabled
    }

    /// The outermost .app a program lives in.
    func bundlePath(_ path: String) -> String? { path.firstRange(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } }

    /// The app's own icon when it lives in a bundle, read once.
    func icon(_ name: String) -> NSImage? {
        if let known = icons[name] { return known }
        let path = groups[name]?.first?.path
        let image = path.flatMap(bundlePath).map { NSWorkspace.shared.icon(forFile: $0) }
        if path != nil { icons[name] = image }
        return image
    }

    /// The grey line under a name and the details for its unfolded view: what it is, what it runs,
    /// who signed it, where it comes from, how it starts. Cached per app: the signature and the
    /// download log are the costly parts, and the panel refreshes every 2 s.
    func explain(_ name: String) -> (line: String?, tip: String?) {
        let procs = groups[name] ?? []
        if let known = explained[name], procs.isEmpty || known.live { return (known.line, known.tip) }
        let path = procs.first?.path
        let gloss = glossary[name]
        let program = path.map { URL(filePath: $0).lastPathComponent } ?? name
        let what = gloss.map { tr($0.what.en, $0.what.fr) } ?? manSummary(program).map { $0.prefix(1).uppercased() + $0.dropFirst() }
        // Helpers share their app's signature and download tag: read them from the outermost bundle.
        let bundle = path.map { bundlePath($0) ?? $0 }
        let signed = bundle.flatMap { signature(path: $0) }
        let who: String? = switch signed {
        case .author(let author): author
        case .adhoc: tr("signed on a Mac, no author", "signée localement, sans auteur")
        case .unsigned: tr("unsigned", "non signée")
        case nil: nil
        }
        let fetched = bundle.flatMap { download(path: $0) }
        let fetchedText = fetched.map { d in tr("downloaded with \(d.agent)", "téléchargée avec \(d.agent)") + (d.host.map { " (\($0))" } ?? "") }
        // Code with no author says nothing by its name: where it lives and where it came from do.
        var origin: String?
        if case .author = signed {} else if path != nil {
            origin = fetchedText ?? path.flatMap { place(path: $0) }.map(placeText) ?? tr("made on this Mac", "créée sur ce Mac")
        }
        let scripts = Array(Set(procs.prefix(8).compactMap { arguments(pid: $0.pid).flatMap(script) })).sorted().prefix(2)
        let service = path.flatMap { services[$0] }
        let how = launchedBy[name].map { tr("launched by \($0)", "lancée par \($0)") }
            ?? (service != nil && who != "Apple" ? tr("starts on its own", "se lance toute seule") : nil)
        // An app's folder is "/"; a tool's is where it was started from, often the clearest clue.
        let folder = bundle == path ? procs.lazy.compactMap { workingDirectory(pid: $0.pid) }.first { $0 != "/" }.map { ($0 as NSString).abbreviatingWithTildeInPath } : nil
        let from = how == nil ? folder.map { tr("from \($0)", "depuis \($0)") } : nil

        let line = [what, scripts.isEmpty ? nil : scripts.joined(separator: ", "), who, origin, how, from].compactMap { $0 }.joined(separator: " · ")
        let created = bundle == path ? path.flatMap { try? FileManager.default.attributesOfItem(atPath: $0)[.creationDate] as? Date } : nil
        let tip = [
            gloss?.note.map { tr($0.en, $0.fr) },
            fetched.map { d in (fetchedText ?? "") + " " + ago(d.date) },
            created.map { tr("File created ", "Fichier créé ") + ago($0) },
            folder.map { tr("Working in ", "Travaille dans ") + $0 },
            service.map { tr("Service: ", "Service : ") + $0 },
            path,
        ].compactMap { $0 }.joined(separator: "\n")
        let about = (line: line.isEmpty ? nil : line, tip: tip.isEmpty ? nil : tip, live: path != nil)
        explained[name] = about
        return (about.line, about.tip)
    }

    func group(_ part: Part) -> PanelModel.Group {
        let what = switch part.kind {
        case .named(let name): name
        case .pythonWorkers: tr("Python parallel workers (multiprocessing)", "calcul parallèle Python (multiprocessing)")
        case .inlineCode: tr("code typed on the command line", "code passé en ligne de commande")
        }
        let since = part.started.map { date in
            let time = date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
            return tr("since \(time)", "depuis \(time)")
        }
        let pids = "PID " + part.pids.prefix(3).map(String.init).joined(separator: ", ") + (part.pids.count > 3 ? "…" : "")
        return .init(title: part.pids.count > 1 ? "\(part.pids.count) × \(what)" : what,
                     detail: [bytes(part.memory), since, part.folder.map { tr("in ", "dans ") + ($0 as NSString).abbreviatingWithTildeInPath }, pids].compactMap { $0 }.joined(separator: " · "),
                     warning: part.leftBehind ? tr("Left behind: the program that started them in a terminal has quit.",
                                                   "Oubliés : le programme qui les a lancés dans un terminal a quitté.") : nil)
    }

    func placeText(_ place: Place) -> String {
        switch place {
        case .homebrew: "Homebrew"
        case .npm: "npm"
        case .cargo: "Cargo"
        case .temporary: tr("in a temporary folder", "dans un dossier temporaire")
        case .build: tr("in a build folder", "dans un dossier de compilation")
        case .downloads: tr("in Downloads", "dans Téléchargements")
        case .home(let folder): tr("in \(folder)", "dans \(folder)")
        }
    }

    func event(_ name: String) -> String {
        guard french else { return name }
        return ["disk writes": "écritures disque", "cpu usage": "CPU", "wakeups": "réveils"][name] ?? name
    }

    func toggleOpenAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSLog("oynky: open at login: \(error)")
        }
        render()
    }
}

/// Share of a full charge: "4 %", "0.3 %".
func charge(_ share: Double) -> String {
    String(format: share < 0.01 ? "%.1f %%" : "%.0f %%", locale: .current, share * 100)
}

/// "25 min", "1 h 10".
func minutes(_ hours: Double) -> String {
    let total = Int((hours * 60).rounded())
    return total < 60 ? "\(total) min" : String(format: "%d h %02d", total / 60, total % 60)
}

func ago(_ date: Date) -> String {
    let relative = RelativeDateTimeFormatter()
    relative.locale = Locale(identifier: french ? "fr" : "en")
    return relative.localizedString(for: date, relativeTo: Date())
}
