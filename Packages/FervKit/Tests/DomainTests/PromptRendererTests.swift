import Domain
import Testing

private let input = PromptInput(
    id: 412,
    title: "Refactor auth",
    description: "Replace legacy middleware.",
    branch: "refactor/auth",
    targetBranch: "main",
    ciSummary: "3/3 checks passed",
    latestReview: "Looks solid."
)

@Test func allPromptVariablesAreReplaced() {
    let template = "{{id}}|{{title}}|{{description}}|{{branch}}|{{target_branch}}|{{ci_summary}}|{{latest_review}}"

    let rendered = PromptRenderer.render(template, input: input)

    #expect(rendered == "412|Refactor auth|Replace legacy middleware.|refactor/auth|main|3/3 checks passed|Looks solid.")
}

@Test func placeholdersInTheIssueBodyAreNotReplacedTwice() {
    let template = "Title: {{title}}\nDescription: {{description}}\nBranch: {{branch}}"
    let input = PromptInput(
        id: 1,
        title: "Handle {{branch}} in titles",
        description: "Do not rewrite {{branch}} or {{title}} inside the description.",
        branch: "fix/real-branch",
        targetBranch: "main",
        ciSummary: "",
        latestReview: ""
    )

    let rendered = PromptRenderer.render(template, input: input)

    #expect(rendered == """
    Title: Handle {{branch}} in titles
    Description: Do not rewrite {{branch}} or {{title}} inside the description.
    Branch: fix/real-branch
    """)
}

@Test func additionalInstructionsAreAppendedAtTheEnd() {
    let template = PromptTemplate(id: .issueImplement, target: .issue, label: "Implement", body: "Body {{id}}")

    let rendered = PromptRenderer.render(template, input: input, additionalInstructions: "  Use tabs.\n")

    #expect(rendered == "Body 412\n\nUse tabs.")
}

@Test func blankAdditionalInstructionsDoNotChangeThePrompt() {
    let template = PromptTemplate(id: .issueImplement, target: .issue, label: "Implement", body: "Body {{id}}")

    #expect(PromptRenderer.render(template, input: input, additionalInstructions: " \n\t ") == "Body 412")
}

@Test func additionalInstructionsApplyOnlyToTheConfiguredRepository() {
    let template = PromptTemplate(id: .issueImplement, target: .issue, label: "Implement", body: "Body {{id}}")
    let settings = Settings(repositoryInstructions: ["acme/web": "Use tabs.", "acme/api": "Use spaces."])

    #expect(settings.renderPrompt(template, input: input, repository: "acme/web") == "Body 412\n\nUse tabs.")
    #expect(settings.renderPrompt(template, input: input, repository: "acme/api") == "Body 412\n\nUse spaces.")
    #expect(settings.renderPrompt(template, input: input, repository: "acme/other") == "Body 412")
}

@Test func defaultTemplatesDoNotMentionAELAndAskForCommitWithoutPush() {
    for language in Language.allCases {
        let templates = DefaultPromptTemplates.templates(for: language)
        #expect(!templates.isEmpty)
        for template in templates {
            #expect(!template.body.lowercased().contains("ael check"))
            #expect(!template.label.lowercased().contains("ael check"))
        }
        for id in [PresetID.issueImplement, .prReview, .prCI, .prRebase] {
            let body = templates.first { $0.id == id }?.body ?? ""
            switch language {
            case .en:
                #expect(body.contains("conventions"))
                #expect(body.contains("tests") || body.contains("test"))
                #expect(body.contains("Commit"))
                #expect(body.contains("do not push"))
            case .ja:
                #expect(body.contains("規約"))
                #expect(body.contains("テスト"))
                #expect(body.contains("コミット"))
                #expect(body.contains("push はしない"))
            }
        }
    }
}
