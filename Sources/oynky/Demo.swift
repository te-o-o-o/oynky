import AppKit
import OynkyCore
import SwiftUI

/// `oynky --demo`: the real glyph and panel over sample data, to work on the design or see an alert
/// without waiting for one. Its own delegate, not MenuBar: it can neither measure nor write.
@MainActor
final class Demo: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: Glyph.slot)
    let popover = PanelPopover()
    let panel = PanelModel()
    let now = Date()

    static func run() -> Never {
        let app = NSApplication.shared
        let demo = Demo()
        app.delegate = demo  // weak, like in MenuBar.run()
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(demo) { app.run() }
        exit(0)
    }

    func applicationDidFinishLaunching(_: Notification) {
        item.button?.target = self
        item.button?.action = #selector(toggle)
        popover.hold(panel)

        panel.changeOpen = { [weak self] id in self?.open(id) }
        panel.changeSort = { [weak self] in self?.panel.sort = $0; self?.fill() }
        panel.changeSpan = { [weak self] in self?.panel.span = $0; self?.fill() }
        panel.ignore = { [weak self] in self?.panel.ignored.append($0); self?.fill() }
        panel.clean = { [weak self] _ in self?.panel.confirming = nil; self?.panel.leftovers = []; self?.panel.cleaned = tr("16 processes stopped.", "16 processus arrêtés.") }
        panel.leftovers = [.init(id: "left:Python", app: "Python", kind: .left, title: "Python", detail: tr("16 processes · 1.1 GB", "16 processus · 1,1 Go"), tip: "")]
        panel.unignore = { [weak self] app in self?.panel.ignored.removeAll { $0 == app }; self?.fill() }
        fill()
        // `--demo -open week` unfolds a line, `-NSRequiresAquaSystemAppearance YES` forces the light look.
        open(UserDefaults.standard.string(forKey: "open"))
        // The status item gets its place in the menu bar after this returns.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.toggle() }
    }

    @objc func toggle() {
        guard !popover.isShown, let button = item.button else { return popover.performClose(nil) }
        popover.show(from: button)
    }

    /// Percent of one core for a given share of this Mac.
    func cpu(_ share: Double) -> Double { share * Double(ProcessInfo.processInfo.activeProcessorCount) }

    /// Points `minutes` apart up to now, with a little life in them.
    func curve(_ count: Int, every minutes: Double, _ value: (Int) -> Double) -> [OynkyCore.Point] {
        (0..<count).map { i in
            Point(time: now - Double(count - 1 - i) * minutes * 60, value: value(i) * (1 + 0.08 * sin(Double(i) * 1.7)))
        }
    }

    func fill() {
        panel.findings = [
            .init(id: "hog:Docker", app: "Docker", kind: .hog, title: tr("Docker is busy in the background", "Docker travaille en arrière-plan"),
                  detail: tr("\(share(cpu(6.2))) of the Mac for 30 min, not in use", "\(share(cpu(6.2))) du Mac depuis 30 min, hors utilisation"), tip: "",
                  why: tr("Containers · Docker Inc · starts on its own", "Conteneurs · Docker Inc · se lance toute seule")),
            .init(id: "climb:Zen", app: "Zen", kind: .climb, title: tr("Zen's memory keeps growing", "La mémoire de Zen ne redescend pas"),
                  detail: tr("1.9 GB → 3.4 GB in 6 h", "1,9 Go → 3,4 Go en 6 h"), tip: "", why: tr("Web browser", "Navigateur web")),
        ].filter { !panel.ignored.contains($0.app) }
        // Types spelled out: the older Swift on the CI gives up on inferring them.
        let running: [(name: String, megabytes: UInt64, use: Double)] = [("Ollama", 640, 0.3), ("AltTab", 109, 0.1), ("Stats", 60, 0.3), ("Rectangle", 40, 0.02)]
        panel.running = running.filter { !panel.ignored.contains($0.name) }.map { app in
            let detail = "\(bytes(app.megabytes << 20)) · \(share(cpu(app.use)))" + tr(" of the Mac", " du Mac")
            return PanelModel.Finding(id: "running:\(app.name)", app: app.name, kind: .install, title: app.name, detail: detail, tip: "",
                                      why: tr("Starts on its own", "Se lance toute seule"))
        }
        panel.now = cpu(10)
        let samples: [(String, Double, Double, UInt64)] = [("Docker", 6.2, 1.9, 2_100), ("Zen", 2.1, 0.8, 3_400), ("Ghostty", 0.8, 0.2, 300), ("Obsidian", 0.4, 0.1, 600), ("Raycast", 0.2, 0.05, 200)]
        let apps = samples.map { AppUsage(name: $0.0, cpu: cpu($0.1), watts: $0.2, memory: $0.3 << 20, processes: 1) }
        panel.rows = ranked(apps, by: panel.sort).map { app in
            .init(name: app.name, about: tr("Sample app", "App d'exemple"), value: figure(app, by: panel.sort))
        }
        let (count, minutes) = switch panel.span {
        case .hour: (60, 1.0)
        case .day: (288, 5.0)
        case .week: (168, 60.0)
        }
        // A hole two thirds of the way: the Mac slept.
        panel.curve = curve(count, every: minutes) { self.cpu($0 > count / 2 ? 10 : 4) }.enumerated().filter { !(count * 6 / 10..<count * 7 / 10).contains($0.offset) }.map(\.element)
        panel.week = (share(cpu(7)), [tr("Third-party apps: 7 % of the Mac on average (week before: 5 %)", "Apps tierces : 7 % du Mac en moyenne (semaine d'avant : 5 %)"),
                                      "Docker 41 % · Zen 28 % · Ghostty 9 %", tr("New: Docker", "Nouvelles : Docker")])
        panel.quiet = [tr("macOS flagged Zen · disk writes · 2 days ago", "macOS a signalé Zen · écritures disque · il y a 2 jours")]
        panel.slices = [.init(name: "Docker", share: 0.14), .init(name: "Zen", share: 0.11), .init(name: "Ghostty", share: 0.04), .init(name: tr("others", "autres"), share: 0.06)]
        panel.batteryMinutes = "3 h 10"
        panel.batteryTip = tr("Sample data.", "Données d'exemple.")
        item.button?.image = Glyph.image(alert: !panel.findings.isEmpty)
    }

    func open(_ id: String?) {
        panel.open = id
        panel.parts = id != "left:Python" ? [] : [
            .init(title: tr("16 × Python parallel workers (multiprocessing)", "16 × calcul parallèle Python (multiprocessing)"),
                  detail: tr("1.1 GB · since 12:06 · in ~/project · PID 6203, 6204, 6205…", "1,1 Go · depuis 12:06 · dans ~/projet · PID 6203, 6204, 6205…"),
                  warning: tr("Left behind: the program that started them in a terminal has quit.", "Oubliés : le programme qui les a lancés dans un terminal a quitté.")),
        ]
        let clock = { (date: Date) in date.formatted(date: .omitted, time: .shortened) }
        switch id {
        case "left:Python": panel.detail = nil
        case "climb:Zen":
            panel.detail = .init(points: curve(25, every: 15) { 1.9 + 1.5 * Double($0) / 24 }, start: now - 6 * 3600, alertFrom: .distantPast, floor: 0,
                                 left: clock(now - 6 * 3600), right: clock(now), label: "Zen")
        case "hog:Docker", "Docker":
            let points = curve(60, every: 1) { self.cpu($0 < 30 ? 0.4 : 6.2) }
            let since = onset(points)
            panel.detail = .init(points: points, start: now - 3600, alertFrom: since, floor: 5, left: clock(now - 3600),
                                 middle: since.map { tr("since \(clock($0))", "depuis \(clock($0))") }, right: clock(now), label: "Docker")
        default:
            panel.detail = .init(points: curve(60, every: 1) { _ in self.cpu(0.8) }, start: now - 3600, floor: 5,
                                 left: clock(now - 3600), right: clock(now), label: id ?? "")
        }
    }
}
