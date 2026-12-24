import Darwin
import Foundation
@testable import OynkyCore
import Testing

@Test func aScriptFileIsUnsigned() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "oynky-\(UUID().uuidString).sh")
    try "#!/bin/sh\necho hi\n".write(to: file, atomically: true, encoding: .utf8)
    #expect(signature(path: file.path) == .unsigned)
}

@Test func theCommandLineAndFolderOfThisProcessAreReadable() {
    #expect(arguments(pid: getpid())?.first.map { URL(filePath: $0).lastPathComponent } == URL(filePath: CommandLine.arguments[0]).lastPathComponent)
    #expect(workingDirectory(pid: getpid()) == FileManager.default.currentDirectoryPath)
}

@Test func interpretersShowTheirScriptOnly() {
    #expect(script(["node", "/Users/me/.npm/_npx/6583/node_modules/.bin/mcp-pdf-server", "--stdio"]) == "mcp-pdf-server")
    #expect(script(["/opt/homebrew/bin/python3", "-u", "-m", "http.server", "8000"]) == "http.server")
    #expect(script(["ruby", "--disable-gems", "server.rb", "--password", "hunter2"]) == "server.rb")
}

@Test func aTokenIsNeverTakenForAScript() {
    #expect(script(["node", "sk9fQ2xLmP4vR7tY1bN8"]) == nil)
    #expect(script(["zen", "file.html"]) == nil)  // not an interpreter
}

@Test func inlineCodeIsNeverTakenForAScript() {
    let code = "from multiprocessing.spawn import spawn_main; spawn_main(tracker_fd=10, pipe_handle=46)"
    #expect(script(["python3", "-c", code]) == nil)
    #expect(script(["python3", "-Bc", code]) == nil)
    #expect(script(["node", "-e", "server.listen"]) == nil)
}

@Test func aPartNeverShowsItsCode() {
    let python = "/opt/homebrew/bin/python3"
    #expect(partKind(path: python, arguments: ["python3", "-c", "from multiprocessing.spawn import spawn_main; spawn_main(pipe_handle=46)"]) == .pythonWorkers)
    #expect(partKind(path: python, arguments: ["python3", "-c", "print('hunter2')"]) == .inlineCode)
    #expect(partKind(path: python, arguments: ["python3", "train.py", "--token", "hunter2"]) == .named("train.py"))
    #expect(partKind(path: "/opt/homebrew/bin/node", arguments: ["node", "sk9fQ2xLmP4vR7tY1bN8"]) == .named("node"))
    #expect(partKind(path: "/Applications/Zen.app/Contents/MacOS/zen", arguments: ["zen", "-c", "x"]) == .named("zen"))
}

@Test func leftBehindNeedsATerminalAndAGoneParent() {
    func job(_ ppid: Int32, _ pgid: Int32, terminal: Bool = true) -> Job { Job(ppid: ppid, pgid: pgid, terminal: terminal, started: .distantPast) }
    let jobs: [Int32: Job] = [
        10: job(1, 9), 11: job(10, 9),  // workers whose program (9) is gone, and their child
        20: job(1, 19, terminal: false),  // a daemon
        30: job(5, 29), 5: job(4, 5),  // the end of a pipeline, its shell still there
        40: job(1, 40),  // heads its own group
        51: job(1, 50), 50: job(5, 50),  // its program still runs
    ]
    #expect(jobs.keys.filter { leftBehind(pid: $0) { jobs[$0] } }.sorted() == [10, 11])
}

@Test func theJobOfThisProcessIsReadable() {
    #expect(job(pid: getpid())?.ppid == getppid())
    #expect(parts([Proc(pid: getpid(), start: 0, path: CommandLine.arguments[0], cpu: 0, energy: 0, memory: 5)]).map(\.pids) == [[getpid()]])
}

@Test func aVersionNamedFileIsNamedAfterItsCommand() {
    #expect(commandName(executable: "/Users/me/.local/share/claude/versions/2.1.306", argv0: "claude") == "claude")
    #expect(commandName(executable: "/opt/homebrew/bin/node", argv0: "node") == nil)
}

@Test func placesAreNamedInWords() {
    let home = "/Users/me"
    #expect(place(path: "/opt/homebrew/Cellar/node/26.10.0_1/bin/node", home: home) == .homebrew)
    #expect(place(path: "/Users/me/.npm/_npx/6583/node_modules/.bin/mcp-pdf-server", home: home) == .npm)
    #expect(place(path: "/Users/me/.cargo/bin/rustc", home: home) == .cargo)
    #expect(place(path: "/private/tmp/claude-501/scratchpad/hog/sneakyhog", home: home) == .temporary)
    #expect(place(path: "/Users/me/workspace/oynky/.build/release/oynky", home: home) == .build)
    #expect(place(path: "/Users/me/Downloads/tool", home: home) == .downloads)
    #expect(place(path: "/Users/me/workspace/tools/sneakyhog", home: home) == .home("~/workspace/tools"))
    #expect(place(path: "/Applications/Zen.app/Contents/MacOS/zen", home: home) == nil)
}

@Test func theQuarantineTagNamesTheDownloaderAndTheDate() throws {
    let tag = "01c1;6ad63226;Zen;24AAF532-ABC5-42B0-B9F5-F26A3C154438"
    #expect(parseQuarantine(tag) == Download(agent: "Zen", date: Date(timeIntervalSince1970: 0x6ad63226), host: nil))
    #expect(parseQuarantine("garbage") == nil)

    // On a real file, as a browser would tag it.
    let file = FileManager.default.temporaryDirectory.appending(path: "oynky-\(UUID().uuidString)")
    try Data().write(to: file)
    _ = tag.withCString { setxattr(file.path, "com.apple.quarantine", $0, strlen($0), 0, 0) }
    #expect(download(path: file.path)?.agent == "Zen")
}
