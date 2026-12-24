import Foundation
import OynkyCore
import Testing

@Test func theCurveAddsThirdPartyAppsAndSkipsApple() {
    let records = [
        Record(time: noon, app: AppUsage(name: "Zen", cpu: 10, watts: 0, memory: 0, processes: 1)),
        Record(time: noon, app: AppUsage(name: "Ghostty", cpu: 5, watts: 0, memory: 0, processes: 1)),
        Record(time: noon, app: AppUsage(name: "WindowServer", cpu: 50, watts: 0, memory: 0, processes: 1, apple: true)),
    ]
    #expect(thirdPartyCurve(records, since: noon - 60, now: noon).map(\.value) == [15])
}

@Test func aBucketAveragesItsMinutesAndAGapHasNoPoint() {
    let zen = { (minute: Double, cpu: Double) in
        Record(time: noon + minute * 60, app: AppUsage(name: "Zen", cpu: cpu, watts: 0, memory: 0, processes: 1))
    }
    // Two minutes in the first 5-minute bucket, none in the second, one in the third.
    let records = [zen(1, 10), zen(2, 20), zen(11, 4)]
    let curve = thirdPartyCurve(records, since: noon, now: noon + 900, bucket: 300)
    #expect(curve.map(\.value) == [15, 4])
    #expect(curve.map(\.time) == [noon + 150, noon + 750])
}

@Test func anAppMissingFromAMinuteCountsAsIdle() {
    let records = [
        Record(time: noon + 60, app: AppUsage(name: "Zen", cpu: 8, watts: 0, memory: 0, processes: 1)),
        Record(time: noon + 120, app: AppUsage(name: "Ghostty", cpu: 3, watts: 0, memory: 0, processes: 1)),
    ]
    #expect(appCurve(records, app: "Zen", since: noon, now: noon + 180).map(\.value) == [8, 0])
}

@Test func theLastBucketIsNeverInTheFuture() {
    let records = [Record(time: noon + 60, app: AppUsage(name: "Zen", cpu: 8, watts: 0, memory: 0, processes: 1))]
    #expect(thirdPartyCurve(records, since: noon, now: noon + 600, bucket: 3600).map(\.time) == [noon + 600])
}

@Test func aMinuteWithoutTheAppHasNoMemoryPoint() {
    let zen = { (minute: Double, memory: UInt64) in
        Record(time: noon + minute * 60, app: AppUsage(name: "Zen", cpu: 0, watts: 0, memory: memory, processes: 1))
    }
    #expect(memoryCurve([zen(1, 100), zen(3, 300)], app: "Zen", since: noon, now: noon + 180).map(\.value) == [100, 300])
}

@Test func theOnsetIsWhereTheCurveStepsUp() {
    let curve = { (values: [Double]) in values.enumerated().map { Point(time: noon + Double($0) * 60, value: $1) } }
    #expect(onset(curve([1, 0, 1, 6, 7, 6])) == noon + 180)
    // A spike before the step is not the step.
    #expect(onset(curve([0, 0, 9, 0, 0, 0, 8, 9, 8, 9, 8, 9])) == noon + 360)
    #expect(onset(curve([6, 7, 6, 7, 6, 7])) == nil)
    #expect(onset(curve([8, 8, 1, 1])) == nil)
    #expect(onset([]) == nil)
}
