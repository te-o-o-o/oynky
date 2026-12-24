import AppKit
import Charts
import OynkyCore
import SwiftUI

/// What the panel shows. MenuBar fills it; the view only draws it and reports clicks back.
@MainActor @Observable
final class PanelModel {
    enum Span: CaseIterable { case hour, day, week }

    struct Finding: Identifiable {
        enum Kind { case hog, climb, report, install }
        var id: String
        var app: String
        var kind: Kind
        var title: String
        var detail: String
        var tip: String
    }

    struct Row: Identifiable {
        var id: String { name }
        var name: String
        var about: String?
        var tip: String
        var value: String
        var spark: [Double]
        var icon: NSImage?
    }

    struct Slice: Identifiable {
        var id: String { name }
        var name: String
        var share: Double
    }

    /// Third-party CPU right now, percent of one core.
    var now: Double?
    var span = Span.hour
    var curve: [OynkyCore.Point] = []
    var findings: [Finding] = []
    /// The findings worth a look (not every install of the week): the count under the figure.
    var watching = 0
    /// The rest of the week (old macOS reports, quiet installs): one line, details on hover.
    var quiet: String?
    var quietTip = ""
    /// The week in progress: a title and a few lines, nil until an hour of it is measured.
    var week: (title: String, lines: [String])?
    var ignored: [String] = []
    var sort = Sort.cpu
    var rows: [Row] = []
    /// Share of a charge per app over 24 hours, biggest first, then "others".
    var battery: [Slice] = []
    var batteryMinutes: String?
    var batteryTip = ""
    /// Nil under `swift run`: login items need the bundled app.
    var openAtLogin: Bool?

    /// Hover state lives here, not in @State: the Command Line Tools ship no SwiftUI macros plugin.
    var hovered: OynkyCore.Point?
    /// The hole under the mouse: no point there, so the header says so instead of a figure.
    var hoveredGap: ClosedRange<Date>?
    var hoveredRow: String?

    var changeSpan: (Span) -> Void = { _ in }
    var changeSort: (Sort) -> Void = { _ in }
    var toggleOpenAtLogin: () -> Void = {}
    var ignore: (String) -> Void = { _ in }
    var unignore: (String) -> Void = { _ in }
}

let accent = Color(nsColor: Feather.accent)
private let purple = Color(red: 0xBF / 255, green: 0x5A / 255, blue: 0xF2 / 255)

struct PanelView: View {
    let model: PanelModel
    var hovered: OynkyCore.Point? { model.hovered }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, 14).padding(.top, 14)
            CurveView(model: model).padding(.top, 4)
            spans.padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 12)
            VStack(alignment: .leading, spacing: 10) {
                if !model.findings.isEmpty || model.quiet != nil || !model.ignored.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        // ponytail: four cards at most keep the panel on screen; a scroll view if weeks get busier.
                        ForEach(model.findings.prefix(4)) { FindingView(finding: $0, model: model) }
                        if model.findings.count > 4 {
                            let more = model.findings.dropFirst(4)
                            Text(tr("+ \(more.count) more: ", "+ \(more.count) autres : ") + more.map(\.title).joined(separator: ", "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                .padding(.horizontal, 4).padding(.top, 4)
                                .help(more.map { "\($0.title): \($0.detail)" }.joined(separator: "\n"))
                        }
                        if let quiet = model.quiet {
                            Text(quiet).font(.caption).foregroundStyle(.secondary)
                                .padding(.horizontal, 4).padding(.top, 4)
                                .help(model.quietTip)
                        }
                        if !model.ignored.isEmpty {
                            Menu(tr("Ignored: ", "Ignorées : ") + model.ignored.joined(separator: ", ")) {
                                ForEach(model.ignored, id: \.self) { app in
                                    Button(tr("Stop ignoring \(app)", "Ne plus ignorer \(app)")) { model.unignore(app) }
                                }
                            }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 4).padding(.top, 2)
                        }
                    }
                    Divider()
                }
                if let week = model.week {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(week.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(week.lines, id: \.self) { Text($0).font(.caption).lineLimit(2) }
                    }
                    .padding(.horizontal, 4)
                    .accessibilityElement(children: .combine)
                    Divider()
                }
                apps
                if !model.battery.isEmpty {
                    Divider()
                    battery
                }
                Divider()
                footer
            }
            .padding(.horizontal, 10).padding(.bottom, 12)
        }
        .frame(width: 372)
        .monospacedDigit()
    }

    // MARK: header and curve

    var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.hoveredGap != nil ? tr("Third-party apps · no measure", "Apps tierces · pas de mesure")
                : hovered.map { tr("Third-party apps · share of the Mac at \(clock($0.time))", "Apps tierces · part du Mac à \(clock($0.time))") }
                ?? tr("Third-party apps · share of the Mac now", "Apps tierces · part du Mac maintenant"))
                .font(.caption).foregroundStyle(.secondary)
            // The whole Mac, not one core: 110 % of one core on 12 cores reads as 9 %.
            Text(model.hoveredGap != nil ? tr("asleep", "en veille")
                : (hovered?.value ?? model.now).map { percent($0 / Double(ProcessInfo.processInfo.activeProcessorCount)) } ?? "–")
                .font(.system(size: 44, weight: .semibold)).tracking(-1.5)
                .foregroundStyle(model.hoveredGap != nil ? Color.secondary : accent)
            Text(summaryLine).font(.caption).foregroundStyle(.secondary)
        }
    }

    var summaryLine: String {
        // Asleep is the likely reason, not a sure one: oynky may simply not have been running.
        if let gap = model.hoveredGap { return tr("From \(clock(gap.lowerBound)) to \(clock(gap.upperBound)): the Mac slept or oynky was not running",
                                                  "De \(clock(gap.lowerBound)) à \(clock(gap.upperBound)) : Mac en veille ou oynky fermé") }
        if let hovered { return ago(hovered.time) }
        switch model.watching {
        case 0: return tr("Nothing suspicious", "Rien de suspect")
        case 1: return tr("1 app to watch", "1 app à surveiller")
        case let n: return tr("\(n) apps to watch", "\(n) apps à surveiller")
        }
    }

    var spans: some View {
        HStack {
            Text(model.span == .hour ? "−1 h" : model.span == .day ? "−24 h" : tr("−7 d", "−7 j"))
            Spacer()
            Picker("", selection: Binding(get: { model.span }, set: { model.changeSpan($0) })) {
                Text("1 h").tag(PanelModel.Span.hour)
                Text("24 h").tag(PanelModel.Span.day)
                Text(tr("7 d", "7 j")).tag(PanelModel.Span.week)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.small)
            Spacer()
            Text(tr("now", "maint."))
        }
        .font(.caption2).foregroundStyle(.secondary)
    }

    // MARK: apps

    var apps: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(tr("Now", "En ce moment")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(get: { model.sort }, set: { model.changeSort($0) })) {
                    Text("CPU").tag(Sort.cpu)
                    Text(tr("Energy", "Énergie")).tag(Sort.energy)
                    Text(tr("Memory", "Mémoire")).tag(Sort.memory)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.mini)
            }
            .padding(.horizontal, 4).padding(.bottom, 4)
            if model.rows.isEmpty {
                Text(tr("Measuring…", "Mesure en cours…")).font(.callout).foregroundStyle(.secondary).padding(4)
            }
            ForEach(model.rows) { RowView(row: $0, model: model) }
        }
    }

    // MARK: battery and footer

    var battery: some View {
        let colors = [accent, Color(red: 1, green: 0.76, blue: 0.68), purple, Color(white: 0.4)]
        let total = model.battery.map(\.share).reduce(0, +)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("Battery · 24 h", "Batterie · 24 h")).foregroundStyle(.secondary)
                Spacer()
                Text(charge(total)).fontWeight(.semibold) + Text(tr(" of a charge", " d'une charge"))
                    + Text(model.batteryMinutes.map { "  ≈ \($0)" } ?? "").foregroundColor(.secondary)
            }
            .font(.caption)
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    ForEach(Array(model.battery.enumerated()), id: \.element.id) { i, slice in
                        colors[min(i, 3)].frame(width: geometry.size.width * slice.share / max(total, 0.0001))
                    }
                }
            }
            .frame(height: 6).clipShape(Capsule())
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 2) {
                ForEach(Array(model.battery.enumerated()), id: \.element.id) { i, slice in
                    HStack(spacing: 4) {
                        Circle().fill(colors[min(i, 3)]).frame(width: 6, height: 6)
                        Text(slice.name).lineLimit(1).truncationMode(.middle)
                        Text(charge(slice.share))
                    }
                }
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .help(model.batteryTip)
        .accessibilityElement(children: .combine)
    }

    var footer: some View {
        HStack {
            if let on = model.openAtLogin {
                Toggle(tr("Open at Login", "Ouvrir à la connexion"), isOn: Binding(get: { on }, set: { _ in model.toggleOpenAtLogin() }))
                    .toggleStyle(.switch).controlSize(.mini).tint(accent)
            }
            Spacer()
            Button(tr("Quit", "Quitter")) { NSApp.terminate(nil) }.controlSize(.small)
        }
        .font(.callout)
        .padding(.horizontal, 4).padding(.top, 2)
    }

    func clock(_ date: Date) -> String {
        date.formatted(date: model.span == .week ? .abbreviated : .omitted, time: .shortened)
    }
}

/// Its own view, so the per-second refresh of the rows does not redraw the chart: it only
/// depends on the curve, the span and the hovered point, which change once a minute or on hover.
struct CurveView: View {
    let model: PanelModel
    var hovered: OynkyCore.Point? { model.hovered }

    /// Breaks the line where minutes are missing (the Mac slept), rather than drawing across.
    var segments: [(segment: String, point: OynkyCore.Point)] {
        var segment = 0
        return model.curve.enumerated().map { i, point in
            if i > 0, point.time.timeIntervalSince(model.curve[i - 1].time) > step * 2.5 { segment += 1 }
            return ("s\(segment)", point)
        }
    }

    /// The holes, from the last point before to the first one after: a dashed grey line and a
    /// faint band bridge them, so the curve reads end to end without passing them off as measured.
    var gaps: [(from: OynkyCore.Point, to: OynkyCore.Point)] {
        zip(model.curve, model.curve.dropFirst()).filter { $1.time.timeIntervalSince($0.time) > step * 2.5 }
    }

    var lone: [OynkyCore.Point] {
        Dictionary(grouping: segments, by: \.segment).values.filter { $0.count == 1 }.map(\.[0].point)
    }

    /// The bucket size: the smallest step between points. The first two may well straddle a hole.
    var step: TimeInterval { zip(model.curve, model.curve.dropFirst()).map { $1.time.timeIntervalSince($0.time) }.min() ?? 60 }

    var body: some View {
        let top = max(model.curve.map(\.value).max() ?? 0, 10) * 1.15
        return Chart {
            ForEach(segments, id: \.point.time) { item in
                AreaMark(x: .value("time", item.point.time), y: .value("cpu", item.point.value), series: .value("segment", item.segment))
                    .foregroundStyle(LinearGradient(colors: [accent.opacity(0.35), accent.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("time", item.point.time), y: .value("cpu", item.point.value), series: .value("segment", item.segment))
                    .foregroundStyle(accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            // A measured bucket alone between two holes draws no line: show it as a dot.
            ForEach(lone, id: \.time) { point in
                PointMark(x: .value("time", point.time), y: .value("cpu", point.value)).foregroundStyle(accent).symbolSize(18)
            }
            ForEach(Array(gaps.enumerated()), id: \.offset) { i, gap in
                RectangleMark(xStart: .value("time", gap.from.time), xEnd: .value("time", gap.to.time))
                    .foregroundStyle(.white.opacity(model.hoveredGap?.lowerBound == gap.from.time ? 0.09 : 0.04))
                    .annotation(position: .overlay, alignment: .bottom) {
                        // Only where there is room for it: a 3-minute hole on the week view gets no moon.
                        if gap.to.time.timeIntervalSince(gap.from.time) > spanLength / 12 {
                            Image(systemName: "moon.zzz").font(.caption).foregroundStyle(.secondary).padding(.bottom, 6)
                        }
                    }
                ForEach([gap.from, gap.to], id: \.time) { point in
                    LineMark(x: .value("time", point.time), y: .value("cpu", point.value), series: .value("segment", "g\(i)"))
                        .foregroundStyle(.white.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 4]))
                }
            }
            if let hovered {
                RuleMark(x: .value("time", hovered.time)).foregroundStyle(.white.opacity(0.35)).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("time", hovered.time), y: .value("cpu", hovered.value))
                    .symbol { Circle().strokeBorder(accent, lineWidth: 2.5).background(Circle().fill(Color(white: 0.14))).frame(width: 10, height: 10) }
            }
        }
        .chartXScale(domain: spanStart...Date())
        .chartYScale(domain: 0...top)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .frame(height: 110)
        .chartOverlay { proxy in
            Rectangle().fill(.clear).contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard case .active(let location) = phase, let time: Date = proxy.value(atX: location.x) else {
                        model.hovered = nil
                        model.hoveredGap = nil
                        return
                    }
                    let gap = gaps.first { $0.from.time < time && time < $0.to.time }
                    model.hoveredGap = gap.map { $0.from.time...$0.to.time }
                    model.hovered = gap != nil ? nil : model.curve.min { abs($0.time.timeIntervalSince(time)) < abs($1.time.timeIntervalSince(time)) }
                }
        }
        .overlay {
            if model.curve.isEmpty {
                Text(tr("Measuring… the curve fills in minute by minute.", "Mesure en cours… la courbe se remplit minute par minute."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(tr("Third-party apps' CPU", "CPU des apps tierces"))
    }

    var spanLength: TimeInterval { model.span == .hour ? 3600 : model.span == .day ? 86400 : 7 * 86400 }
    var spanStart: Date { Date(timeIntervalSinceNow: -spanLength) }

}

struct FindingView: View {
    let finding: PanelModel.Finding
    let model: PanelModel
    var hovering: Bool { model.hoveredRow == finding.id }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(finding.kind == .hog ? Color(white: 0.11) : .white)
                .frame(width: 26, height: 26)
                .background(color, in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 1) {
                Text(finding.title).font(.callout.weight(.semibold)).lineLimit(1)
                Text(finding.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if hovering {
                Button { model.ignore(finding.app) } label: { Image(systemName: "eye.slash") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help(tr("Ignore \(finding.app): no more alerts about it", "Ignorer \(finding.app) : plus d'alerte à son sujet"))
                    .accessibilityLabel(tr("Ignore \(finding.app)", "Ignorer \(finding.app)"))
            }
        }
        .padding(8)
        .background(.white.opacity(hovering ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 10))
        .onHover { model.hoveredRow = $0 ? finding.id : nil }
        .help(finding.tip)
        .accessibilityElement(children: .combine)
    }

    var symbol: String {
        switch finding.kind {
        case .hog: "clock"
        case .climb: "chart.line.uptrend.xyaxis"
        case .report: "exclamationmark.triangle"
        case .install: "arrow.down.app"
        }
    }

    var color: Color {
        switch finding.kind {
        case .hog: accent
        case .climb: purple
        case .report: .orange
        case .install: .blue
        }
    }
}

struct RowView: View {
    let row: PanelModel.Row
    let model: PanelModel
    var hovering: Bool { model.hoveredRow == row.id }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon = row.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Text(row.name.prefix(1)).font(.caption.weight(.semibold)).foregroundStyle(Color(white: 0.9))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(white: 0.23), in: RoundedRectangle(cornerRadius: 7))
                }
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).font(.callout.weight(.medium)).lineLimit(1)
                if let about = row.about {
                    Text(about).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                }
            }
            Spacer(minLength: 6)
            Spark(values: row.spark).stroke(accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(width: 28, height: 14)
            Text(row.value).font(.caption.weight(.semibold)).frame(width: 62, alignment: .trailing)
        }
        .padding(.vertical, 5).padding(.horizontal, 4)
        .background(.white.opacity(hovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 8))
        .onHover { model.hoveredRow = $0 ? row.id : nil }
        .help(row.tip)
        .accessibilityElement(children: .combine)
    }
}

/// An app's CPU over the last hour, scaled to its own peak: its shape, not its size.
struct Spark: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1 else { return path }
        let top = max(values.max() ?? 0, 1)
        for (i, value) in values.enumerated() {
            let point = CGPoint(x: rect.width * CGFloat(i) / CGFloat(values.count - 1), y: rect.height * (1 - value / top))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
