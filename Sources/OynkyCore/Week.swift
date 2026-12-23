import Foundation

/// A week told in a few figures: the third-party CPU on average, the apps behind it, and what
/// changed from the week before. Averages run over the minutes measured, so a week the Mac
/// mostly slept compares fairly with a busy one, and a week in progress with a whole one.
public struct Week: Equatable, Sendable {
    /// Third-party apps together, percent of one core, averaged over the measured minutes.
    public var cpu: Double
    /// The same for the 7 days before `from`; nil when they were not measured.
    public var previous: Double?
    /// Up to three apps, biggest first, with their share of the third-party CPU (0...1).
    public var top: [Share]
    /// At least 1 % on average this week, not seen the week before.
    public var newcomers: [String]
    /// At least doubled, and by 1 point or more: before and after, percent of one core.
    public var risers: [Change]
    public var minutes: Int

    public struct Share: Equatable, Sendable {
        public var name: String
        public var share: Double
    }

    public struct Change: Equatable, Sendable {
        public var name: String
        public var before: Double
        public var after: Double

        public init(name: String, before: Double, after: Double) {
            self.name = name
            self.before = before
            self.after = after
        }
    }
}

/// The week from `from` to `to`, compared with the 7 days before `from`. Pass records from
/// `from` minus 7 days.
public func week(_ records: [Record], from: Date, to: Date) -> Week {
    let thirdParty = records.filter { !$0.app.apple }
    let now = thirdParty.filter { $0.time >= from && $0.time < to }
    let before = thirdParty.filter { $0.time >= from - 7 * 86400 && $0.time < from }
    let apps = summary(now), old = Dictionary(summary(before).map { ($0.name, $0.cpu) }, uniquingKeysWith: +)
    let total = apps.map(\.cpu).reduce(0, +)
    let measuredBefore = !before.isEmpty
    return Week(
        cpu: total,
        previous: measuredBefore ? old.values.reduce(0, +) : nil,
        top: total > 0 ? ranked(apps, by: .cpu).prefix(3).map { .init(name: $0.name, share: $0.cpu / total) } : [],
        newcomers: measuredBefore ? ranked(apps, by: .cpu).filter { $0.cpu >= 1 && old[$0.name] == nil }.map(\.name) : [],
        risers: measuredBefore ? ranked(apps, by: .cpu).compactMap { app in
            guard let was = old[app.name], app.cpu >= was * 2, app.cpu - was >= 1 else { return nil }
            return .init(name: app.name, before: was, after: app.cpu)
        } : [],
        minutes: Set(now.map(\.time)).count)
}
