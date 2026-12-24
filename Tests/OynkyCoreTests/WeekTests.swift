import Foundation
@testable import OynkyCore
import Testing

private func at(_ day: Double, _ name: String, _ cpu: Double, apple: Bool = false) -> Record {
    Record(time: noon + day * 86400, app: AppUsage(name: name, cpu: cpu, watts: 0, memory: 0, processes: 1, apple: apple))
}

@Test func aWeekAveragesThirdPartyAppsOverItsMinutes() {
    let records = [at(0, "Zen", 6), at(0, "claude", 2), at(1, "Zen", 2), at(1, "WindowServer", 50, apple: true)]
    let w = week(records, from: noon, to: noon + 7 * 86400)
    #expect(w.cpu == 5)  // (8 + 2) / 2 minutes
    #expect(w.top.map(\.name) == ["Zen", "claude"])
    #expect(w.top.map(\.share) == [0.8, 0.2])
    #expect(w.minutes == 2)
    #expect(w.previous == nil)
    #expect(w.newcomers.isEmpty)  // nothing to compare with
}

@Test func aWeekNamesNewcomersAndRisers() {
    let records = [at(-3, "Zen", 2), at(-3, "DBeaver", 1),
                   at(1, "Zen", 2.5), at(1, "DBeaver", 3), at(1, "Thaw", 1.5), at(1, "tiny", 0.5)]
    let w = week(records, from: noon, to: noon + 7 * 86400)
    #expect(w.previous == 3)
    #expect(w.newcomers == ["Thaw"])
    #expect(w.risers == [.init(name: "DBeaver", before: 1, after: 3)])
}
