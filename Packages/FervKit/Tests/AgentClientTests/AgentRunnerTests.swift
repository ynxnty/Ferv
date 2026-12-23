import AgentClient
import Domain
import Foundation
import Testing

/// A stand-in for Devin CLI that runs in a real pseudo terminal.
private struct FakeCLI {
    let directory: URL
    let client: AgentClient
    let prompts: URL

    init(_ script: String) throws {
        directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appending(path: "ferv-runner-tests-\(UUID().uuidString)")
        prompts = directory.appending(path: "prompts")
        client = AgentClient(promptDirectory: prompts)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "devin")
        try Data("#!/bin/bash\n\(script)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    func start(prompt: String = "Do it") throws -> any TerminalProcess {
        try client.start(AgentLaunch(
            profile: .devinCLI, executablePath: directory.appending(path: "devin").path, start: .prompt(prompt),
            directory: directory.path, size: TerminalSize(columns: 91, rows: 23)
        ))
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

/// Reads until the process exits, answering with `reply` as soon as `trigger` appears.
private func run(_ process: any TerminalProcess, when trigger: String? = nil, _ reply: () async -> Void = {}) async -> (String, TerminalExit?) {
    var output = Data()
    var exit: TerminalExit?
    var trigger = trigger
    for await event in process.events {
        switch event {
        case .output(let data): output.append(data)
        case .exit(let value): exit = value
        }
        if let text = trigger, String(decoding: output, as: UTF8.self).contains(text) {
            trigger = nil
            await reply()
        }
    }
    return (String(decoding: output, as: UTF8.self), exit)
}

@Test(.timeLimit(.minutes(1))) func runsInARealTerminalInsideTheWorktree() async throws {
    let cli = try FakeCLI("""
    [ -t 0 ] && [ -t 1 ] && echo "terminal: yes"
    echo control > /dev/tty && echo "size: $(stty size)"
    echo "directory: $PWD"
    echo "arguments: $*"
    while [ $# -gt 0 ]; do [ "$1" = --prompt-file ] && { stat -f 'mode: %Lp' "$2"; echo "file: $2"; cat "$2"; }; shift; done
    exit 7
    """)
    defer { cli.remove() }

    let (output, exit) = await run(try cli.start(prompt: "日本語 `quoted` $HOME"))

    #expect(output.contains("terminal: yes"))
    #expect(output.contains("control"))
    #expect(output.contains("size: 23 91"))
    #expect(output.contains("\(cli.directory.path)\r\n"))
    #expect(output.contains("arguments: --process-model in-process"))
    #expect(output.contains("日本語 `quoted` $HOME"))
    #expect(output.contains("mode: 600"))
    #expect(exit == .code(7))
    let file = try #require(output.split(separator: "\r\n").first { $0.hasPrefix("file: ") }?.dropFirst(6))
    #expect(!FileManager.default.fileExists(atPath: String(file)))
}

@Test(.timeLimit(.minutes(1))) func inputAndResizingReachTheProcess() async throws {
    let cli = try FakeCLI("""
    trap 'echo "now: $(stty size)"' WINCH
    stty -echo; echo ready; read -r line; echo "got: ${#line} ${line:0:3}"; read -r _; exit 0
    """)
    defer { cli.remove() }
    let process = try cli.start()

    let (output, exit) = await run(process, when: "ready") {
        process.resize(to: TerminalSize(columns: 120, rows: 40))
        process.send(Data("abc".utf8) + Data(repeating: 0x78, count: 500) + Data("\n".utf8))
        process.send(Data("\n".utf8))
    }

    #expect(output.contains("now: 40 120"))
    #expect(output.contains("got: 503 abc"))
    #expect(exit == .code(0))
}

@Test(.timeLimit(.minutes(1))) func terminatingLeavesNoProcessBehind() async throws {
    // Children that ignore hang-ups, or that moved to their own process group, must end as well.
    let cli = try FakeCLI("""
    trap '' HUP TERM
    (trap '' HUP TERM; exec sleep 300) & echo "child: $!"
    set -m; sleep 300 & echo "group: $!"
    echo ready; wait; sleep 300
    """)
    defer { cli.remove() }
    let process = try cli.start()

    let (output, exit) = await run(process, when: "ready") { await process.terminate() }

    #expect(exit == .signal(SIGKILL))
    let pids = output.matches(of: /(?:child|group): (\d+)/).compactMap { pid_t($0.1) }
    #expect(pids.count == 2)
    #expect(pids.allSatisfy { kill($0, 0) != 0 })
}

@Test(.timeLimit(.minutes(1))) func aLeftoverChildDoesNotHideTheExit() async throws {
    let cli = try FakeCLI("sleep 30 & echo bye; exit 3")
    defer { cli.remove() }
    let (output, exit) = await run(try cli.start())
    #expect(output.contains("bye"))
    #expect(exit == .code(3))
}

@Test(.timeLimit(.minutes(1))) func aMissingExecutableIsExplainedInTheTerminal() async throws {
    let cli = try FakeCLI("")
    cli.remove()
    try FileManager.default.createDirectory(at: cli.directory, withIntermediateDirectories: true)
    defer { cli.remove() }
    let (output, exit) = await run(try cli.start())
    #expect(output.contains("devin"))
    #expect(exit == .code(127) || exit == .code(126))
}

@Test func inProcessModeIsAlwaysRequested() {
    var profile = CLIProfile.devinCLI
    profile.argsTemplate = "--model {{model}}"
    let arguments = AgentClient().command(for: profile, promptFile: "/p", executablePath: nil).arguments
    #expect(arguments == ["--process-model", "in-process", "--model", "swe-2.1"])
}

@Test func statusesFollowTheSignals() {
    let apply = { (signals: [AgentSignal]) in signals.reduce(SessionStatus.unknown) { $0.applying($1) } }
    #expect(apply([.idle]) == .ready)
    #expect(apply([.idle, .working]) == .running)
    #expect(apply([.working, .waitingForApproval]) == .waitingForApproval)
    #expect(apply([.working, .waitingForApproval, .idle]) == .ready)
    #expect(apply([.working, .waitingForAnswer]) == .waitingForAnswer)
    #expect(apply([.working, .done]) == .completed)
    #expect(apply([.working, .done, .idle]) == .completed)
    #expect(apply([.working, .unrecognized("failed")]) == .unknown)
    #expect(SessionStatus.stopped.applying(.working) == .stopped)
}

@Test func resumingLeavesOutThePrompt() {
    var profile = CLIProfile.devinCLI
    let resume = { AgentClient().resumeCommand(for: profile, conversationID: "abc", executablePath: nil).arguments }
    #expect(resume() == [
        "--process-model", "in-process", "--model", "swe-2.1", "--permission-mode", "normal", "--resume", "abc",
    ])
    profile.argsTemplate = "--prompt-file={{prompt_file}} --model {{model}}"
    #expect(resume() == ["--process-model", "in-process", "--model", "swe-2.1", "--resume", "abc"])
}

@Test(.timeLimit(.minutes(1))) func readsTheStoredConversationsOfADirectory() async throws {
    let cli = try FakeCLI("""
    [ "$1 $2 $3" = "list --format json" ] || exit 1
    [ -f broken ] && { echo "not json"; exit 0; }
    echo "[{\\"id\\":\\"$(basename "$PWD")\\",\\"short_id\\":\\"x\\",\\"last_activity_at\\":1797999376,\\"state\\":null}]"
    """)
    defer { cli.remove() }
    let list = { await cli.client.conversations(in: cli.directory.path, executablePath: cli.directory.appending(path: "devin").path) }

    #expect(await list() == [
        AgentConversation(id: cli.directory.lastPathComponent, lastActivityAt: Date(timeIntervalSince1970: 1_797_999_376)),
    ])
    try Data().write(to: cli.directory.appending(path: "broken"))
    #expect(await list() == nil)
}

@Test(.timeLimit(.minutes(1))) func promptsLeftBehindByACrashAreRemoved() async throws {
    let cli = try FakeCLI("exit 0")
    defer { cli.remove() }
    try FileManager.default.createDirectory(at: cli.prompts, withIntermediateDirectories: true)
    let (old, recent) = (cli.prompts.appending(path: "old.md"), cli.prompts.appending(path: "recent.md"))
    for file in [old, recent] { try Data("private".utf8).write(to: file) }
    try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-90_000)], ofItemAtPath: old.path)

    _ = await run(try cli.start())

    // Another Session may be about to read the recent one.
    #expect(try FileManager.default.contentsOfDirectory(atPath: cli.prompts.path) == ["recent.md"])
}
