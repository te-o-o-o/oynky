import AppKit
import Charts
import OynkyCore
import SwiftUI

/// What the panel shows. MenuBar fills it; the view only draws it and reports clicks back.
@MainActor @Observable
final class PanelModel {
    enum Span { case hour, day, week }

    struct Finding: Identifiable {
        enum Kind { case hog, climb, report, install, left }
        var id: String
        var app: String
        var kind: Kind
        var title: String
        var detail: String
        /// The full sentence, for the notification.
        var tip: String
        /// What the app is and how it starts, once unfolded.
        var why: String?
        var icon: NSImage?
    }

    struct Row: Identifiable {
        var id: String { name }
        var name: String
        var about: String?
        var tip: String?
        var value: String
        var icon: NSImage?
    }

    struct Slice: Identifiable {
        var id: String { name }
        var name: String
        var share: Double
    }

    /// The curve of the unfolded finding or app.
    struct Detail {
        var points: [OynkyCore.Point]
        var start: Date
        /// Vermilion from there on: when the trouble began, `.distantPast` for all of it.
        var alertFrom: Date?
        /// The smallest top of the scale, so that noise does not look like a mountain.
        var floor: Double
        var left: String
        var middle: String?
        var right: String
        var label: String
    }

    /// Processes of the unfolded app that run the same thing.
    struct Group: Identifiable {
        var id: String { title }
        var title: String
        var detail: String
        /// Their program quit without closing them.
        var warning: String?
    }

    static let weekly = "week"
    static let battery = "battery"

    /// The one unfolded line: a finding, an app, the week or the battery. One at a time
    /// keeps the panel short.
    var open: String?
    var detail: Detail?
    var parts: [Group] = []

    /// By app, the processes whose program quit without closing them.
    var leftovers: [Finding] = []
    /// The app whose leftovers wait for a second click before they are stopped.
    var confirming: String?
    /// Said under the list after a clean-up.
    var cleaned: String?

    /// Third-party CPU right now, percent of one core.
    var now: Double?
    var findings: [Finding] = []
    /// How many apps are behind the findings: the headline.
    var watching: Int { Set(findings.map(\.app)).count }
    /// Running all the time out of sight, biggest memory first: what one may have forgotten. News, not a problem.
    var running: [Finding] = []
    var allRunning = false
    var sort = Sort.cpu
    var rows: [Row] = []

    var span = Span.hour
    var curve: [OynkyCore.Point] = []
    /// The week in progress: its share of the Mac and a few lines, nil until an hour of it is measured.
    var week: (share: String, lines: [String])?
    /// The rest of the week: old macOS reports, installs that left nothing running.
    var quiet: [String] = []

    /// Share of a charge per app over 24 hours, biggest first, then "others".
    var slices: [Slice] = []
    var batteryMinutes: String?
    var batteryTip = ""

    var ignored: [String] = []
    /// Nil under `swift run`: login items need the bundled app.
    var openAtLogin: Bool?

    /// Hover state lives here, not in @State: the Command Line Tools ship no SwiftUI macros plugin.
    var hovered: OynkyCore.Point?
    /// The hole under the mouse: no point there, so the figure's caption says so instead of a figure.
    var hoveredGap: ClosedRange<Date>?
    /// The height of what the panel holds: past the screen's, it scrolls.
    var height: CGFloat = 600

    var changeOpen: (String?) -> Void = { _ in }
    var changeSpan: (Span) -> Void = { _ in }
    var changeSort: (Sort) -> Void = { _ in }
    var toggleOpenAtLogin: () -> Void = {}
    var ignore: (String) -> Void = { _ in }
    var unignore: (String) -> Void = { _ in }
    var clean: (String) -> Void = { _ in }
}

/// The same popover for the app and the demo.
final class PanelPopover: NSPopover {
    /// Sees the clicks in other apps while the panel is open.
    private var outside: Any?

    func hold(_ panel: PanelModel) {
        behavior = .transient
        // No arrow, like the system's own menu bar panels. AppKit has no public switch for it:
        // should this one go away, the arrow comes back and nothing else changes.
        if responds(to: Selector(("setShouldHideAnchor:"))) { setValue(true, forKey: "shouldHideAnchor") }
        let host = NSHostingController(rootView: PanelView(model: panel))
        host.sizingOptions = .preferredContentSize
        contentViewController = host
        NotificationCenter.default.addObserver(self, selector: #selector(closed), name: NSPopover.didCloseNotification, object: self)
    }

    func show(from button: NSStatusBarButton) {
        // Without this the popover takes the menu bar's look, dark or light with the wallpaper, not the system's.
        appearance = NSApp.effectiveAppearance
        // Forced: macOS may refuse a plain `activate()` to a menu bar app, and the first click in the panel is then lost
        // on waking oynky up (the settings menu needed two).
        NSApp.activate(ignoringOtherApps: true)
        show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // `.transient` only closes it once oynky is the active app, which macOS may refuse to a menu bar app.
        outside = outside ?? NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.performClose(nil) }
        }
    }

    /// No monitor while closed: it would wake oynky on every click.
    @objc private func closed(_: Notification) {
        outside.map(NSEvent.removeMonitor)
        outside = nil
    }
}

struct PanelView: View {
    let model: PanelModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .padding(.bottom, -1)  // its last line gives way to the footer's, which stays while it scrolls
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            // Room for the footer and the popover's arrow.
            .frame(height: min(model.height, (NSScreen.main?.visibleFrame.height ?? 800) - 75))
            line
            footer
        }
        .font(.system(size: 13))
        .foregroundStyle(Theme.ink)
        .frame(width: 380)
        .background(Theme.background)
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            line
            ForEach(model.findings) { finding in
                FindingView(finding: finding, model: model)
                line
            }
            if !model.leftovers.isEmpty || model.cleaned != nil {
                leftovers
                line
            }
            if !model.running.isEmpty {
                running
                line
            }
            apps
            line
            if model.week != nil || !model.quiet.isEmpty {
                week
                line
            }
            if !model.slices.isEmpty {
                battery
                line
            }
        }
        .monospacedDigit()
    }

    var line: some View { Theme.line.frame(height: 1) }

    /// The whole state at a glance: how many apps to watch, how busy the Mac is, and since when.
    var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(model.watching == 0 ? tr("Nothing suspicious", "Rien de suspect")
                    : model.watching == 1 ? tr("1 app to watch", "1 app à surveiller")
                    : tr("\(model.watching) apps to watch", "\(model.watching) apps à surveiller"))
                    .font(.system(size: 20, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                FigureView(model: model)
            }
            HistoryCurve(model: model)
            Picker("", selection: Binding(get: { model.span }, set: { model.changeSpan($0) })) {
                Text(tr("1 hour", "1 heure")).tag(PanelModel.Span.hour)
                Text(tr("24 hours", "24 heures")).tag(PanelModel.Span.day)
                Text(tr("7 days", "7 jours")).tag(PanelModel.Span.week)
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small)
        }
        .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 14)
    }

    // MARK: apps

    func sectionHeader(_ title: String, _ note: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(note)
        }
        .font(.system(size: 12)).foregroundStyle(Theme.dim)
        .padding(.horizontal, 16)
    }

    var leftovers: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(tr("Left behind", "Processus oubliés"), tr("their program has quit", "leur programme a quitté"))
            ForEach(model.leftovers) { FindingView(finding: $0, model: model) }
            if let cleaned = model.cleaned {
                Text(cleaned).font(.system(size: 12)).foregroundStyle(Theme.dim)
                    .padding(.horizontal, 16).padding(.vertical, 6)
            }
        }
        .padding(.top, 14).padding(.bottom, 4)
    }

    var running: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(tr("Always running", "Tournent en permanence"), model.running.count == 1 ? "1 app" : "\(model.running.count) apps")
            ForEach(model.allRunning ? model.running : Array(model.running.prefix(4))) { FindingView(finding: $0, model: model) }
            if model.running.count > 4 {
                let more = model.running.count - 4
                Button(model.allRunning ? tr("Show fewer", "En voir moins") : more == 1 ? tr("Show 1 more", "Voir 1 autre") : tr("Show \(more) more", "Voir les \(more) autres")) {
                    model.allRunning.toggle()
                }
                .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
                .padding(.leading, 50).padding(.vertical, 6)  // under the names, past the icons
            }
        }
        .padding(.top, 14).padding(.bottom, 4)
    }

    var apps: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(tr("Now", "En ce moment")).foregroundStyle(Theme.dim)
                Spacer()
                Menu {
                    Picker("", selection: Binding(get: { model.sort }, set: { model.changeSort($0) })) {
                        ForEach(Sort.allCases, id: \.self) { Text(sortName($0)).tag($0) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                } label: {
                    HStack(spacing: 10) {
                        Text(sortName(model.sort))
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .foregroundStyle(Theme.dim)
                .accessibilityLabel(tr("Sort by", "Trier par"))
            }
            .font(.system(size: 12))
            .padding(.horizontal, 16).padding(.bottom, 4)
            ForEach(model.rows) { RowView(row: $0, model: model) }
        }
        .padding(.top, 14).padding(.bottom, 8)
    }

    func sortName(_ sort: Sort) -> String {
        switch sort {
        case .cpu: tr("CPU, share of the Mac", "CPU, part du Mac")
        case .energy: tr("Energy", "Énergie")
        case .memory: tr("Memory", "Mémoire")
        }
    }

    // MARK: week and battery

    var week: some View {
        Fold(id: PanelModel.weekly, model: model, height: 40) {
            Text(tr("This week", "Cette semaine"))
            Spacer()
            if let week = model.week {
                Text(tr("\(week.share) on average", "\(week.share) en moyenne")).foregroundStyle(Theme.dim)
            }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if let week = model.week { lines(week.lines) }
                if !model.quiet.isEmpty { lines(model.quiet) }
            }
        }
    }

    func lines(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(lines.enumerated()), id: \.offset) { Text($1).lineLimit(2) }
        }
        .foregroundStyle(Theme.dim)
        .accessibilityElement(children: .combine)
    }

    var battery: some View {
        Fold(id: PanelModel.battery, model: model, height: 40) {
            Text(tr("Battery over 24 h", "Batterie sur 24 h"))
            Spacer()
            let total = charge(model.slices.map(\.share).reduce(0, +))
            Text(tr("\(total) of a charge", "\(total) d'une charge")).foregroundStyle(Theme.dim)
        } content: {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.slices) { slice in
                    HStack {
                        Text(slice.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(charge(slice.share))
                    }
                    .accessibilityElement(children: .combine)
                }
                Text((model.batteryMinutes.map { tr("About \($0) of battery. ", "Environ \($0) d'autonomie. ") } ?? "") + model.batteryTip)
                    .foregroundStyle(Theme.dim).padding(.top, 2)
            }
        }
    }

    // MARK: footer

    var footer: some View {
        HStack {
            // Only the bundled app knows its version: nothing after the name under `swift run`.
            Text(["oynky", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String].compactMap(\.self).joined(separator: " "))
                .font(.system(size: 12))
            Spacer()
            Menu {
                if let on = model.openAtLogin {
                    Toggle(tr("Open at Login", "Ouvrir à la connexion"), isOn: Binding(get: { on }, set: { _ in model.toggleOpenAtLogin() }))
                    Divider()
                }
                if !model.ignored.isEmpty {
                    ForEach(model.ignored, id: \.self) { app in
                        Button(tr("Stop ignoring \(app)", "Ne plus ignorer \(app)")) { model.unignore(app) }
                    }
                    Divider()
                }
                Button(tr("Quit oynky", "Quitter oynky")) { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(tr("Settings", "Réglages"))
        }
        .foregroundStyle(Theme.dim)
        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 6)
    }
}

// MARK: lines that unfold

/// A line that unfolds what is behind it, and folds the one that was open.
struct Fold<Label: View, Content: View>: View {
    let id: String
    let model: PanelModel
    var height: CGFloat?
    @ViewBuilder var label: Label
    @ViewBuilder var content: Content
    var open: Bool { model.open == id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { model.changeOpen(open ? nil : id) } label: {
                HStack(spacing: 10) {
                    label
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.dim)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .frame(height: height)
                .padding(.horizontal, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? tr("unfolded", "déplié") : tr("folded", "replié"))
            if open {
                content.fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 14)
            }
        }
    }
}

struct Dot: View {
    var body: some View { Circle().fill(Theme.mark).frame(width: 7, height: 7) }
}

struct AppIcon: View {
    let name: String
    let icon: NSImage?

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon).resizable()
            } else {
                Text(name.prefix(1).uppercased()).font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.tile, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// A finding under its vermilion dot; an app that keeps running, or left processes behind, under its own icon.
struct FindingView: View {
    let finding: PanelModel.Finding
    let model: PanelModel
    var alert: Bool { finding.kind != .install && finding.kind != .left }

    var body: some View {
        Fold(id: finding.id, model: model) {
            if alert { Dot() } else { AppIcon(name: finding.app, icon: finding.icon) }
            VStack(alignment: .leading, spacing: 1) {
                Text(alert ? finding.title : finding.app).fontWeight(alert ? .semibold : .medium)
                Text(finding.detail).foregroundStyle(Theme.dim)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, alert ? 11 : 7)
            Spacer(minLength: 0)
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                DetailCurve(model: model)
                PartsView(parts: model.parts)
                if let why = finding.why { Text(why).foregroundStyle(Theme.dim).textSelection(.enabled) }
                if finding.kind != .left {
                    Button(tr("Ignore \(finding.app)", "Ignorer \(finding.app)")) { model.ignore(finding.app) }
                        .help(tr("No more alerts about it. Undo it from the settings.", "Plus d'alerte à son sujet. Annulable dans les réglages."))
                } else if model.confirming == finding.app {
                    Text(tr("Stop them? Anything they have not saved is lost.", "Les arrêter ? Ce qu'ils n'ont pas enregistré sera perdu."))
                    HStack(spacing: 8) {
                        Button(tr("Stop them", "Les arrêter")) { model.clean(finding.app) }.foregroundStyle(Theme.warning)
                        Button(tr("Cancel", "Annuler")) { model.confirming = nil }
                    }
                } else {
                    Button(tr("Clean up…", "Nettoyer…")) { model.confirming = finding.app }
                }
            }
            .buttonStyle(Pill())
            .padding(.leading, alert ? 17 : 34)  // under the title, past the dot or the icon
        }
    }
}

struct Pill: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// What the unfolded app is made of. Selectable: the PIDs are for Activity Monitor or a terminal.
struct PartsView: View {
    let parts: [PanelModel.Group]

    var body: some View {
        if !parts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(parts) { part in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(part.title).fontWeight(.medium)
                        Text(part.detail).foregroundStyle(Theme.dim)
                        if let warning = part.warning { Text(warning).foregroundStyle(Theme.warning) }
                    }
                }
            }
            .font(.system(size: 12)).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct RowView: View {
    let row: PanelModel.Row
    let model: PanelModel

    var body: some View {
        Fold(id: row.id, model: model, height: 36) {
            AppIcon(name: row.name, icon: row.icon)
            Text(row.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            if model.findings.contains(where: { $0.app == row.name }) {
                Dot().accessibilityLabel(tr("to watch", "à surveiller"))
            }
            Text(row.value).lineLimit(1)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if let about = row.about { Text(about) }
                DetailCurve(model: model)
                PartsView(parts: model.parts)
                if let tip = row.tip { Text(tip).foregroundStyle(Theme.dim).textSelection(.enabled) }
            }
            .font(.system(size: 12))
            .padding(.leading, 34)  // under the name, past the icon
        }
    }
}

// MARK: curves

/// Its own view, so the refresh of the rows every 2 s does not redraw the chart: it only
/// depends on the detail, which changes once a minute.
struct DetailCurve: View {
    let model: PanelModel

    var body: some View {
        if let detail = model.detail, detail.points.count > 1 {
            VStack(spacing: 4) {
                CurveView(points: detail.points, start: detail.start, alertFrom: detail.alertFrom, floor: detail.floor)
                    .frame(height: 56)
                    .accessibilityLabel(detail.label)
                HStack {
                    Text(detail.left)
                    Spacer()
                    if let middle = detail.middle {
                        Text(middle).foregroundStyle(Theme.warning)
                        Spacer()
                    }
                    Text(detail.right)
                }
                .font(.system(size: 12)).foregroundStyle(Theme.dim)
            }
        }
    }
}

/// Third-party CPU now, or at the point of the curve under the mouse. Its own view, so hovering
/// the curve redraws only the figure.
struct FigureView: View {
    let model: PanelModel

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(model.hoveredGap != nil ? "–" : (model.hovered?.value ?? model.now).map(share) ?? "–")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.sage)
            Text(caption).font(.system(size: 12)).foregroundStyle(Theme.dim)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    var caption: String {
        // Asleep is the likely reason, not a sure one: oynky may simply not have been running.
        if model.hoveredGap != nil { return tr("asleep, or oynky closed", "veille, ou oynky fermé") }
        if let time = model.hovered?.time {
            return time.formatted(model.span == .week ? .dateTime.weekday().hour().minute() : .dateTime.hour().minute())
        }
        return model.now == nil ? tr("measuring…", "mesure en cours…") : tr("of the Mac, third-party apps", "du Mac, apps tierces")
    }
}

/// Third-party CPU over the chosen span; hover it for any minute.
struct HistoryCurve: View {
    let model: PanelModel

    var body: some View {
        if model.curve.isEmpty {
            Text(tr("The curve fills in minute by minute.", "La courbe se remplit minute par minute."))
                .foregroundStyle(Theme.dim).frame(maxWidth: .infinity, minHeight: 84)
        } else {
            CurveView(points: model.curve, start: Date(timeIntervalSinceNow: -length), floor: 10, hover: model)
                .frame(height: 84)
                .accessibilityLabel(tr("Third-party apps' CPU", "CPU des apps tierces"))
        }
    }

    var length: TimeInterval { model.span == .hour ? 3600 : model.span == .day ? 86400 : 7 * 86400 }
}

/// A plain line, vermilion from the moment the trouble began.
struct CurveView: View {
    let points: [OynkyCore.Point]
    let start: Date
    var alertFrom: Date?
    var floor: Double
    /// Where to report the point under the mouse; nil draws a still curve.
    var hover: PanelModel?

    /// The one curve to read at a glance has color and a body; the small ones stay grey lines.
    var color: Color { hover == nil ? Theme.curve : Theme.sage }

    struct Piece: Identifiable {
        var id: String { "\(segment) \(point.time.timeIntervalSince1970)" }
        var segment: Int
        var alert: Bool
        var point: OynkyCore.Point
    }

    /// Breaks the line where minutes are missing (the Mac slept), rather than drawing across, and
    /// starts a new piece where the alert begins, from the point before so the line stays whole.
    var pieces: [Piece] {
        var segment = 0
        var pieces: [Piece] = []
        for (i, point) in points.enumerated() {
            let alert = alertFrom.map { point.time >= $0 } ?? false
            if let last = pieces.last {
                let gap = point.time.timeIntervalSince(points[i - 1].time) > step * 2.5
                if gap || alert != last.alert { segment += 1 }
                if !gap, alert != last.alert { pieces.append(Piece(segment: segment, alert: alert, point: last.point)) }
            }
            pieces.append(Piece(segment: segment, alert: alert, point: point))
        }
        return pieces
    }

    /// A measured bucket alone between two holes draws no line: show it as a dot.
    var lone: [Piece] { Dictionary(grouping: pieces, by: \.segment).values.filter { $0.count == 1 }.map(\.[0]) }

    /// The holes, from the last point before to the first one after: a dashed line bridges them,
    /// so the curve reads end to end without passing them off as measured.
    var gaps: [(from: OynkyCore.Point, to: OynkyCore.Point)] {
        zip(points, points.dropFirst()).filter { $1.time.timeIntervalSince($0.time) > step * 2.5 }
    }

    /// The bucket size: the smallest step between points. The first two may well straddle a hole.
    var step: TimeInterval { zip(points, points.dropFirst()).map { $1.time.timeIntervalSince($0.time) }.min() ?? 60 }

    var body: some View {
        let top = max(points.map(\.value).max() ?? 0, floor) * 1.15
        Chart {
            RuleMark(y: .value("value", 0)).foregroundStyle(Theme.line).lineStyle(StrokeStyle(lineWidth: 1))
            if let alertFrom, alertFrom > start {
                RuleMark(x: .value("time", alertFrom)).foregroundStyle(Theme.mark).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            if hover != nil {
                ForEach(pieces) { piece in
                    AreaMark(x: .value("time", piece.point.time), y: .value("value", piece.point.value), series: .value("segment", piece.segment))
                        .foregroundStyle(color.opacity(0.18))
                }
            }
            ForEach(pieces) { piece in
                LineMark(x: .value("time", piece.point.time), y: .value("value", piece.point.value), series: .value("segment", piece.segment))
                    .foregroundStyle(piece.alert ? Theme.mark : color)
                    .lineStyle(StrokeStyle(lineWidth: piece.alert ? 2 : 1.6, lineCap: .round, lineJoin: .round))
            }
            ForEach(lone) { piece in
                PointMark(x: .value("time", piece.point.time), y: .value("value", piece.point.value))
                    .foregroundStyle(piece.alert ? Theme.mark : color).symbolSize(12)
            }
            ForEach(Array(gaps.enumerated()), id: \.offset) { i, gap in
                ForEach([gap.from, gap.to], id: \.time) { point in
                    LineMark(x: .value("time", point.time), y: .value("value", point.value), series: .value("segment", -1 - i))
                        .foregroundStyle(color.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, lineCap: .round, dash: [2, 4]))
                }
            }
            if let point = hover?.hovered {
                RuleMark(x: .value("time", point.time)).foregroundStyle(Theme.curve).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("time", point.time), y: .value("value", point.value)).foregroundStyle(Theme.ink).symbolSize(36)
            }
        }
        .chartXScale(domain: start...Date())
        .chartYScale(domain: 0...top)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            if let hover {
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        guard case .active(let location) = phase, let time: Date = proxy.value(atX: location.x) else {
                            hover.hovered = nil
                            hover.hoveredGap = nil
                            return
                        }
                        let gap = gaps.first { $0.from.time < time && time < $0.to.time }
                        hover.hoveredGap = gap.map { $0.from.time...$0.to.time }
                        hover.hovered = gap != nil ? nil : points.min { abs($0.time.timeIntervalSince(time)) < abs($1.time.timeIntervalSince(time)) }
                    }
            }
        }
    }
}
