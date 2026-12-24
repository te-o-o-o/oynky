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
    let item = NSStatusBar.system.statusItem(withLength: Feather.size.width + 6)
    let popover = NSPopover()
    let panel = PanelModel()
    let history = History(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "oynky"))
    var monitor = Monitor()
    var timer: Timer?
    var panelOpen = false
    var closedAt = Date.distantPast
    var alerting: Bool?
    var sway: CALayer?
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
    var services: [String: String] = [:]
    var explained: [String: (line: String?, tip: String?, live: Bool)] = [:]
    var icons: [String: NSImage?] = [:]
    /// Apps the user asked to ignore: dropped from every finding, so they neither ring nor sway the feather.
    var ignored = Set(UserDefaults.standard.stringArray(forKey: MenuBar.ignoredKey) ?? [])
    static let ignoredKey = "ignored"
    /// The week in progress, for the panel: it reads up to 14 days of history, so not on every open.
    var weekCache: (at: Date, text: (title: String, lines: [String]))?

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
        item.button?.wantsLayer = true

        popover.behavior = .transient
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)  // dark first, like the Papaye mockup
        let host = NSHostingController(rootView: PanelView(model: panel))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        panel.changeSpan = { [weak self] span in self?.panel.span = span; self?.drawCurve() }
        panel.changeSort = { [weak self] sort in self?.panel.sort = sort; self?.render() }
        panel.toggleOpenAtLogin = { [weak self] in self?.toggleOpenAtLogin() }
        panel.ignore = { [weak self] app in self?.setIgnored(app, true) }
        panel.unignore = { [weak self] app in self?.setIgnored(app, false) }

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
                drawCurve()
            }
            judge()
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
    /// `detailed` adds the grey explanation line: the panel only, as it reads signatures.
    func findings(detailed: Bool = true) -> [(finding: PanelModel.Finding, notify: Bool)] {
        let now = Date()
        let about = { (name: String) in detailed ? self.about(name) : "" }
        var list: [(PanelModel.Finding, Bool)] = []
        for app in ranked(hogs, by: .cpu) {
            let body = tr("\(percent(app.cpu)) CPU on average for 30 minutes, while you were not using it.",
                          "\(percent(app.cpu)) de CPU en moyenne depuis 30 minutes, sans que vous l'utilisiez.")
            list.append((.init(id: "hog:\(app.name)", app: app.name, kind: .hog,
                               title: tr("\(app.name) is busy in the background", "\(app.name) travaille en arrière-plan"),
                               detail: tr("\(percent(app.cpu)) CPU for 30 min", "\(percent(app.cpu)) de CPU depuis 30 min") + about(app.name),
                               tip: body), true))
        }
        for climb in climbs {
            list.append((.init(id: "climb:\(climb.name)", app: climb.name, kind: .climb,
                               title: tr("\(climb.name)'s memory keeps growing", "La mémoire de \(climb.name) ne redescend pas"),
                               detail: tr("\(bytes(climb.from)) → \(bytes(climb.to)) in 6 h", "\(bytes(climb.from)) → \(bytes(climb.to)) en 6 h") + about(climb.name),
                               tip: tr("From \(bytes(climb.from)) to \(bytes(climb.to)) in 6 hours, never coming back down.",
                                       "De \(bytes(climb.from)) à \(bytes(climb.to)) en 6 heures, sans jamais redescendre.")), true))
        }
        for report in flagged {
            list.append((.init(id: "report:\(report.name):\(report.event)", app: report.name, kind: .report,
                               title: tr("macOS flagged \(report.name)", "macOS a signalé \(report.name)"),
                               detail: event(report.event) + " · " + ago(report.date),
                               tip: report.detail), report.date > now - 86400))  // a first launch must not dig up the whole week
        }
        for install in installed {
            let use = sinceInstall[install.name]
            let running = monitor.last.map { longLived($0, app: install.name) } ?? 0
            var detail = tr("Installed", "Installée") + " " + ago(install.added)
            if let use { detail += " · " + percent(use.cpu) }
            var tip = detail
            if install.kind == .daemon { tip += tr(". Runs as root: not measured.", ". Tourne en root : non mesurée.") }
            if running > 0 { tip += tr(". \(running) processes running for over an hour.", ". \(running) processus actifs depuis plus d'une heure.") }
            let finding = PanelModel.Finding(id: "install:\(install.name)", app: install.name, kind: .install,
                                             title: running > 0 ? tr("\(install.name) keeps running", "\(install.name) tourne en permanence") : install.name,
                                             detail: detail, tip: tip)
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
    func describe(from: Date, to: Date) -> (title: String, lines: [String])? {
        let w = OynkyCore.week(history.records(since: from - Self.week), from: from, to: to)
        guard w.minutes >= 60 else { return nil }  // an hour at least, or the averages mean nothing
        let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
        let mac = { (cpu: Double) in percent(cpu / cores) }
        var lines = [tr("Third-party apps: \(mac(w.cpu)) of the Mac on average", "Apps tierces : \(mac(w.cpu)) du Mac en moyenne")
            + (w.previous.map { tr(" (week before: \(mac($0)))", " (semaine d'avant : \(mac($0)))") } ?? "")]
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
        return (tr("Your week", "Votre semaine"), lines)
    }

    func about(_ name: String) -> String {
        explain(name).line.map { " · " + $0 } ?? ""
    }

    /// Two states only: still and colorless while nothing is found, teal and swaying on a finding.
    func updateIcon() {
        let fresh = flagged.contains { $0.date > Date(timeIntervalSinceNow: -86400) }
        let alert = !hogs.isEmpty || !climbs.isEmpty || fresh
        // Only on a change: every new image makes menu bar managers (Thaw, Bartender) query the item again.
        guard alert != alerting, let button = item.button else { return }
        alerting = alert
        sway?.removeFromSuperlayer()
        sway = nil
        if alert {
            // An empty image of the same size keeps the button's layout; the layer draws the feather.
            button.image = NSImage(size: Feather.size)
            let layer = Feather.swayingLayer(in: button.bounds, scale: button.window?.backingScaleFactor ?? 2)
            button.layer?.addSublayer(layer)
            sway = layer
        } else {
            button.image = Feather.image(color: .black, template: true)
        }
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
        NSApp.activate()  // so the panel gets the mouse and closes on a click elsewhere
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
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
        }
        if services.isEmpty { services = launchServices() }  // ~40 ms for ~850 plists, once
        if weekCache.map({ now.timeIntervalSince($0.at) > 15 * 60 }) ?? true {
            let since = weekStart(now)
            let day = since.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: french ? "fr" : "en")))
            weekCache = describe(from: since, to: now + 1).map { (now, (tr("This week so far · since \(day)", "Semaine en cours · depuis \(day)"), $0.lines)) }
        }
        drawCurve()
        render()
        schedule()
    }

    func popoverDidClose(_: Notification) {
        closedAt = Date()
        panelOpen = false
        lastDay = []
        schedule()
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
        let now = Date()
        panel.now = monitor.last == nil || monitor.live.isEmpty ? nil : monitor.live.filter { !$0.apple }.map(\.cpu).reduce(0, +)
        let list = findings()
        panel.findings = list.filter(\.notify).map(\.finding)
        panel.watching = panel.findings.count
        let quiet = list.filter { !$0.notify }.map(\.finding)
        let reports = quiet.filter { $0.kind == .report }.count, installs = quiet.count - reports
        let parts = [reports == 0 ? nil : reports == 1 ? tr("1 macOS report", "1 rapport de macOS") : tr("\(reports) macOS reports", "\(reports) rapports de macOS"),
                     installs == 0 ? nil : installs == 1 ? tr("1 install", "1 installation") : tr("\(installs) installs", "\(installs) installations")].compactMap { $0 }
        panel.quiet = parts.isEmpty ? nil : tr("Also this week: ", "Aussi cette semaine : ") + parts.joined(separator: " · ")
        panel.quietTip = quiet.map { "\($0.title): \($0.detail)" }.joined(separator: "\n")
        panel.ignored = ignored.sorted()
        panel.week = weekCache?.text
        panel.rows = ranked(monitor.live, by: panel.sort).prefix(5).map { app in
            let about = explain(app.name)
            let value = switch panel.sort {
            case .cpu: percent(app.cpu)
            case .energy: milliwatts(app.watts)
            case .memory: bytes(app.memory)
            }
            let spark = appCurve(recent, app: app.name, since: now - 3600, now: now).map(\.value)
            let tip = [about.tip, tr("Curve: CPU over the last hour.", "Courbe : CPU sur la dernière heure.")].compactMap { $0 }.joined(separator: "\n\n")
            return PanelModel.Row(name: app.name, about: about.line, tip: tip, value: value, spark: spark, icon: icon(app.name))
        }
        if let battery {
            let shares = day.mapValues { $0 / battery.capacity }.sorted { $0.value > $1.value }
            var slices = shares.prefix(3).map { PanelModel.Slice(name: $0.key, share: $0.value) }
            let others = shares.dropFirst(3).map(\.value).reduce(0, +)
            if others > 0 { slices.append(.init(name: tr("others", "autres"), share: others)) }
            panel.battery = slices
            let draw = UserDefaults.standard.object(forKey: Self.drawKey) as? Double
            panel.batteryMinutes = draw.map { minutes(day.values.reduce(0, +) / $0) }
            panel.batteryTip = draw.map { tr("Minutes at the Mac's usual draw on battery, \(String(format: "%.1f", $0)) W.",
                                             "Minutes au rythme habituel du Mac sur batterie, \(String(format: "%.1f", $0)) W.") }
                ?? tr("Minutes appear once the Mac has run on battery.", "Les minutes apparaissent quand le Mac a tourné sur batterie.")
        }
        panel.openAtLogin = Bundle.main.bundleIdentifier == nil ? nil : SMAppService.mainApp.status == .enabled
    }

    /// The app's own icon when it lives in a bundle, read once.
    func icon(_ name: String) -> NSImage? {
        if let known = icons[name] { return known }
        let path = groups[name]?.first?.path
        let bundle = path.flatMap { path in path.firstRange(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } }
        let image = bundle.map { NSWorkspace.shared.icon(forFile: $0) }
        if path != nil { icons[name] = image }
        return image
    }

    /// The grey line under a name and the details for its tooltip: what it is, what it runs,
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
        let bundle = path.map { path in path.firstRange(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } ?? path }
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
        let folder = bundle == path ? procs.lazy.compactMap { workingDirectory(pid: $0.pid) }.first { $0 != "/" }.map(tilde) : nil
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

    func tilde(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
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
