import Foundation

/// One point of a curve: when, and how much CPU (percent of one core).
public struct Point: Equatable, Sendable {
    public var time: Date
    public var cpu: Double

    public init(time: Date, cpu: Double) {
        self.time = time
        self.cpu = cpu
    }
}

/// The CPU of every third-party app together, one point per bucket from `since` to `now`.
/// A bucket averages the minutes it holds; a bucket with no minute (the Mac slept, oynky was
/// not running) has no point, so the curve shows a gap there rather than a fake zero.
public func thirdPartyCurve(_ records: [Record], since: Date, now: Date, bucket: TimeInterval = 60) -> [Point] {
    var minutes: [Date: Double] = [:]
    for r in records where !r.app.apple && r.time > since && r.time <= now {
        minutes[r.time, default: 0] += r.app.cpu
    }
    return buckets(minutes, since: since, now: now, bucket: bucket)
}

/// One app's CPU, one point per bucket. Minutes where the app was not recorded count as idle:
/// the history only keeps apps above 0.1 % CPU or 50 MB, so a missing app used next to nothing.
public func appCurve(_ records: [Record], app: String, since: Date, now: Date, bucket: TimeInterval = 60) -> [Point] {
    var minutes: [Date: Double] = [:]
    for r in records where r.time > since && r.time <= now {
        minutes[r.time, default: 0] += r.app.name == app ? r.app.cpu : 0
    }
    return buckets(minutes, since: since, now: now, bucket: bucket)
}

private func buckets(_ minutes: [Date: Double], since: Date, now: Date, bucket: TimeInterval) -> [Point] {
    var sums: [Int: (cpu: Double, count: Int)] = [:]
    for (time, cpu) in minutes {
        let index = Int(time.timeIntervalSince(since) / bucket)
        let old = sums[index] ?? (0, 0)
        sums[index] = (old.cpu + cpu, old.count + 1)
    }
    return sums.keys.sorted().map { index in
        // The last bucket is still filling: its middle may lie in the future, so it is drawn at now.
        Point(time: min(since + (Double(index) + 0.5) * bucket, now), cpu: sums[index]!.cpu / Double(sums[index]!.count))
    }
}
