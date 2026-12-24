import Foundation
@testable import OynkyCore
import Testing

private let old = Date(timeIntervalSince1970: 1_000)
private func job(_ ppid: Int32, _ pgid: Int32, started: Date = old) -> Job { Job(ppid: ppid, pgid: pgid, terminal: true, started: started) }
private func proc(_ pid: Int32) -> Proc { Proc(pid: pid, start: 0, path: "/opt/homebrew/bin/python3", cpu: 0, energy: 0, memory: 0) }

@Test func leftoversSkipWhatJustStartedAndWhatStillHasItsProgram() {
    let now = old + 120
    let jobs = [10: job(1, 9), 11: job(1, 9, started: now - 5), 12: job(5, 12)] as [Int32: Job]
    let found = leftovers(Snapshot(time: 0, procs: [proc(10), proc(11), proc(12)]), now: now) { jobs[$0] }
    #expect(found == [Leftover(proc: proc(10), started: old)])
}

@Test func onlyTheSameProcessStillLeftBehindIsStopped() {
    let listed = [10, 11, 12, 13].map { Leftover(proc: proc($0), started: old) }
    let jobs = [
        10: job(1, 9),  // still there
        11: job(1, 9, started: old + 50),  // its pid went to another process
        12: job(5, 12),  // heads its own group now
    ] as [Int32: Job]  // 13 has quit
    var signalled: [Int32] = []
    stop(listed, lookup: { jobs[$0] }, signal: { signalled.append($0) })
    #expect(signalled == [10])
}
