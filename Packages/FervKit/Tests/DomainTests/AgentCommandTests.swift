import Domain
import Testing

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
    let command = profile().command(promptFile: "/tmp/prompt.md")

    #expect(command.executable == "devin")
    #expect(command.arguments == [
        "--model", "swe-2.1",
        "--permission-mode", "normal",
        "--prompt-file", "/tmp/prompt.md",
    ])
}

@Test func valuesWithSpacesAndSymbolsStayInOneArgument() {
    let command = profile(
        model: "my model; rm -rf /",
        argsTemplate: "--model {{model}} --prompt-file {{prompt_file}}"
    ).command(promptFile: "/tmp/my prompt; $(whoami).md")

    #expect(command.arguments == [
        "--model", "my model; rm -rf /",
        "--prompt-file", "/tmp/my prompt; $(whoami).md",
    ])
}

@Test func quotedTemplateValuesStayInOneArgument() {
    let command = profile(argsTemplate: "--model=\"{{model}}\" --prompt-file '{{prompt_file}}'").command(promptFile: "/tmp/p.md")
    #expect(command.arguments == ["--model=swe-2.1", "--prompt-file", "/tmp/p.md"])
}

@Test func autonomousAddsSandboxOnce() {
    let command = profile(permissionMode: .autonomous).command(promptFile: "/tmp/p.md")
    #expect(command.arguments.filter { $0 == "--sandbox" }.count == 1)

    let alreadySandboxed = profile(
        argsTemplate: "--permission-mode {{permission_mode}} --sandbox",
        permissionMode: .autonomous
    ).command(promptFile: "/tmp/p.md")
    #expect(alreadySandboxed.arguments.filter { $0 == "--sandbox" }.count == 1)
}

@Test func nonAutonomousModesDoNotAddSandbox() {
    let command = profile(permissionMode: .normal).command(promptFile: "/tmp/p.md")
    #expect(!command.arguments.contains("--sandbox"))
}

@Test func previewQuotesArgumentsThatNeedIt() {
    let command = profile(model: "my model").command(promptFile: "/tmp/p.md", executable: "/Applications/Devin.app/devin")
    #expect(command.preview == "/Applications/Devin.app/devin --model 'my model' --permission-mode normal --prompt-file /tmp/p.md")
}
