import Darwin
import Foundation

/// A process its program left behind (`leftBehind(pid:)`), with what proves later that it is still the same one.
public struct Leftover: Equatable, Sendable {
    public var proc: Proc
    public var started: Date
}

/// Every process left behind for over a minute: a program that is quitting may still be closing its own.
public func leftovers(_ snapshot: Snapshot, now: Date = Date(), lookup: (Int32) -> Job? = job(pid:)) -> [Leftover] {
    snapshot.procs.compactMap { proc in
        guard let job = lookup(proc.pid), now.timeIntervalSince(job.started) > 60, leftBehind(pid: proc.pid, lookup: lookup) else { return nil }
        return Leftover(proc: proc, started: job.started)
    }
}

/// The only place where oynky signals a process, and only on the user's confirmed click.
/// Asks them to quit (SIGTERM, never SIGKILL). Each one is checked again first: a pid may have
/// been given to another program since the list was drawn. Returns the pids it asked.
@discardableResult
public func stop(_ leftovers: [Leftover], lookup: (Int32) -> Job? = job(pid:), signal: (Int32) -> Void = { kill($0, SIGTERM) }) -> [Int32] {
    // All checked before the first signal: stopping a parent changes what its children look like.
    let same = leftovers.map(\.proc.pid).enumerated().filter { i, pid in
        pid > 1 && lookup(pid)?.started == leftovers[i].started && leftBehind(pid: pid, lookup: lookup)
    }.map(\.element)
    same.forEach(signal)
    return same
}
