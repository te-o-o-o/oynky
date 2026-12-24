import Foundation
import OynkyCore

let help = """
    usage: oynky                  start the menu bar app
           oynky --demo           show the panel with sample data, nothing measured or written
           oynky top [--interval SECONDS] [--limit N] [--sort cpu|energy|memory]

    top ranks the apps that used the most over the interval (default 5 s, top 15, by cpu).
    Helpers and background processes count towards the app they ship in.
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("oynky: \(message)\n\n\(help)\n".utf8))
    exit(2)
}

// The same figures in the table and in the menu.
func percent(_ cpu: Double) -> String { String(format: "%.1f %%", locale: .current, cpu) }
/// CPU as a share of the whole Mac, the panel's only unit: 110 % of one core on 12 cores reads "9.2 %".
func share(_ cpu: Double) -> String {
    let share = cpu / Double(ProcessInfo.processInfo.activeProcessorCount)
    return share > 0 && share < 0.05 ? "< " + percent(0.1) : percent(share)
}
func milliwatts(_ watts: Double) -> String { String(format: "%.0f mW", watts * 1000) }
func bytes(_ memory: UInt64) -> String { ByteCountFormatter.string(fromByteCount: Int64(memory), countStyle: .memory) }

/// The figure an app is ranked by, as the panel shows it.
func figure(_ app: AppUsage, by sort: Sort) -> String {
    switch sort {
    case .cpu: share(app.cpu)
    case .energy: milliwatts(app.watts)
    case .memory: bytes(app.memory)
    }
}

func command(_ arguments: [String]) -> Never {
    var args = arguments
    guard args.first == "top" else {
        if ["-h", "--help"].contains(args.first) {
            print(help)
            exit(0)
        }
        fail("unknown command \(args[0])")
    }
    args.removeFirst()

    var interval = 5.0
    var limit = 15
    var sort = Sort.cpu
    while !args.isEmpty {
        let flag = args.removeFirst()
        guard !args.isEmpty else { fail("\(flag) needs a value") }
        let value = args.removeFirst()
        switch flag {
        case "--interval":
            guard let seconds = Double(value), seconds > 0 else { fail("bad interval \(value)") }
            interval = seconds
        case "--limit":
            guard let n = Int(value), n > 0 else { fail("bad limit \(value)") }
            limit = n
        case "--sort":
            guard let s = Sort(rawValue: value) else { fail("bad sort \(value)") }
            sort = s
        default: fail("bad option \(flag) \(value)")
        }
    }

    let first = snapshot()
    Thread.sleep(forTimeInterval: interval)
    let last = snapshot(after: first)

    func cell(_ s: String, _ width: Int) -> String {
        String(repeating: " ", count: max(0, width - s.count)) + s
    }

    print("APP".padding(toLength: 32, withPad: " ", startingAt: 0) + cell("CPU", 9) + cell("ENERGY", 10) + cell("MEMORY", 10) + cell("PROCS", 7))
    for app in ranked(usage(from: first, to: last), by: sort).prefix(limit) {
        print(
            String(app.name.prefix(31)).padding(toLength: 32, withPad: " ", startingAt: 0)
                + cell(percent(app.cpu), 9) + cell(milliwatts(app.watts), 10) + cell(bytes(app.memory), 10) + cell(String(app.processes), 7)
        )
    }
    if last.unreadable > 0 {
        print("\n\(last.unreadable) processes of other users skipped (system daemons): run with sudo to include them.")
    }
    exit(0)
}
