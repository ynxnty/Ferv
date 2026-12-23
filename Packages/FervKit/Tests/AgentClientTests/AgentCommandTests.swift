import AgentClient
import Domain
import Foundation
import Testing

private func makeClient() -> AgentClient {
    AgentClient(
        environment: [:],
        homeDirectory: URL(fileURLWithPath: "/tmp"),
        appBundleDirectories: [],
        homebrewDirectories: []
    )
}

private func profile(
    model: String = "swe-2.1",
    argsTemplate: String = "--model {{model}} --permission-mode {{permission_mode}} --prompt-file {{prompt_file}}",
    permissionMode: PermissionMode = .normal
) -> CLIProfile {
    CLIProfile(
        id: "test",
        name: "Test",
        binary: "devin",
        model: model,
        argsTemplate: argsTemplate,
        permissionMode: permissionMode,
        enabled: true
    )
}

@Test func commandReplacesAllPlaceholders() {
    let command = makeClient().command(for: profile(), promptFile: "/tmp/prompt.md", executablePath: nil)

    #expect(command.executable == "devin")
    #expect(command.arguments == [
        "--process-model", "in-process",
        "--model", "swe-2.1",
        "--permission-mode", "normal",
        "--prompt-file", "/tmp/prompt.md",
    ])
}

@Test func valuesWithSpacesAndSymbolsStayInOneArgument() {
    let command = makeClient().command(
        for: profile(
            model: "my model; rm -rf /",
            argsTemplate: "--model {{model}} --prompt-file {{prompt_file}}"
        ),
        promptFile: "/tmp/my prompt; $(whoami).md",
        executablePath: nil
    )

    #expect(command.arguments == [
        "--process-model", "in-process",
        "--model", "my model; rm -rf /",
        "--prompt-file", "/tmp/my prompt; $(whoami).md",
    ])
}

@Test func quotedTemplateValuesStayInOneArgument() {
    let command = makeClient().command(
        for: profile(argsTemplate: "--model=\"{{model}}\" --prompt-file '{{prompt_file}}'"),
        promptFile: "/tmp/p.md",
        executablePath: nil
    )
    #expect(command.arguments == ["--process-model", "in-process", "--model=swe-2.1", "--prompt-file", "/tmp/p.md"])
}

@Test func autonomousAddsSandboxOnce() {
    let client = makeClient()
    let command = client.command(for: profile(permissionMode: .autonomous), promptFile: "/tmp/p.md", executablePath: nil)
    #expect(command.arguments.filter { $0 == "--sandbox" }.count == 1)

    let alreadySandboxed = client.command(
        for: profile(
            argsTemplate: "--permission-mode {{permission_mode}} --sandbox",
            permissionMode: .autonomous
        ),
        promptFile: "/tmp/p.md",
        executablePath: nil
    )
    #expect(alreadySandboxed.arguments.filter { $0 == "--sandbox" }.count == 1)
}

@Test func nonAutonomousModesDoNotAddSandbox() {
    let command = makeClient().command(for: profile(permissionMode: .normal), promptFile: "/tmp/p.md", executablePath: nil)
    #expect(!command.arguments.contains("--sandbox"))
}

@Test func previewQuotesArgumentsThatNeedIt() {
    let command = makeClient().command(
        for: profile(model: "my model"),
        promptFile: "/tmp/p.md",
        executablePath: "/Applications/Devin.app/devin"
    )
    #expect(command.preview == "/Applications/Devin.app/devin --process-model in-process --model 'my model' --permission-mode normal --prompt-file /tmp/p.md")
}
