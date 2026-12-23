import Domain
import Testing

@Test func replacesEveryKnownPlaceholder() {
    let template = "{{a}}-{{b}}-{{a}}"
    #expect(TemplateRenderer.render(template, values: ["a": "one", "b": "two"]) == "one-two-one")
}

@Test func insertedValuesAreNotScannedAgain() {
    let template = "Title: {{title}}\nBranch: {{branch}}"
    let rendered = TemplateRenderer.render(template, values: [
        "title": "Fix {{branch}} handling",
        "branch": "fix/{{branch}}",
    ])
    #expect(rendered == "Title: Fix {{branch}} handling\nBranch: fix/{{branch}}")
}

@Test func unknownPlaceholdersAreLeftAlone() {
    #expect(TemplateRenderer.render("{{known}} {{unknown}}", values: ["known": "ok"]) == "ok {{unknown}}")
}
