import Foundation

/// One point of a curve: when, and how much: CPU (percent of one core) or memory (bytes).
public struct Point: Equatable, Sendable {
    public var time: Date
    public var value: Double

    public init(time: Date, value: Double) {
        self.time = time
        self.value = value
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

/// One app's memory, one point per bucket. Unlike the CPU, a minute without the app has no point:
/// its memory did not drop to zero, it was not recorded.
public func memoryCurve(_ records: [Record], app: String, since: Date, now: Date, bucket: TimeInterval = 60) -> [Point] {
    var minutes: [Date: Double] = [:]
    for r in records where r.app.name == app && r.time > since && r.time <= now {
        minutes[r.time] = Double(r.app.memory)
    }
    return buckets(minutes, since: since, now: now, bucket: bucket)
}

/// When a curve stepped up: the point that best splits it into a low part and a high one, where
/// the running sum of what each point lacks from the average peaks. One spike does not move it.
/// Nil without a clear step (the high part at least twice the low one): busy all along, or flat.
public func onset(_ points: [Point]) -> Date? {
    guard points.count > 1 else { return nil }
    let average = points.map(\.value).reduce(0, +) / Double(points.count)
    var sum = 0.0, best = 0.0, split = 0
    for (i, point) in points.enumerated() {
        sum += average - point.value
        if sum > best { (best, split) = (sum, i + 1) }
    }
    guard split > 0, split < points.count else { return nil }
    let mean = { (part: ArraySlice<Point>) in part.map(\.value).reduce(0, +) / Double(part.count) }
    return mean(points[split...]) >= 2 * mean(points[..<split]) ? points[split].time : nil
}

private func buckets(_ minutes: [Date: Double], since: Date, now: Date, bucket: TimeInterval) -> [Point] {
    var sums: [Int: (value: Double, count: Int)] = [:]
    for (time, value) in minutes {
        let index = Int(time.timeIntervalSince(since) / bucket)
        let old = sums[index] ?? (0, 0)
        sums[index] = (old.value + value, old.count + 1)
    }
    return sums.keys.sorted().map { index in
        // The last bucket is still filling: its middle may lie in the future, so it is drawn at now.
        Point(time: min(since + (Double(index) + 0.5) * bucket, now), value: sums[index]!.value / Double(sums[index]!.count))
    }
}
