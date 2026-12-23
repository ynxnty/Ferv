/// Turns a prompt template and its input into the prompt sent to the agent.
/// This is independent of any view so it can be used by sessions and tested directly.
public enum PromptRenderer {
    /// The variables available to prompt templates.
    public static let variables = ["id", "title", "description", "branch", "target_branch", "ci_summary", "latest_review"]

    public static func render(_ template: String, input: PromptInput) -> String {
        TemplateRenderer.render(template, values: [
            "id": String(input.id),
            "title": input.title,
            "description": input.description,
            "branch": input.branch,
            "target_branch": input.targetBranch,
            "ci_summary": input.ciSummary,
            "latest_review": input.latestReview,
        ])
    }

    public static func render(_ template: PromptTemplate, input: PromptInput, additionalInstructions: String = "") -> String {
        let rendered = render(template.body, input: input)
        return appendAdditionalInstructions(additionalInstructions, to: rendered)
    }

    public static func appendAdditionalInstructions(_ instructions: String, to prompt: String) -> String {
        let trimmed = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return prompt }
        let base = prompt.trimmingCharacters(in: .newlines)
        return base + "\n\n" + trimmed
    }
}

public extension Settings {
    /// Renders a prompt for one repository, adding that repository's extra instructions at the end.
    func renderPrompt(_ template: PromptTemplate, input: PromptInput, repository: String) -> String {
        PromptRenderer.render(template, input: input, additionalInstructions: additionalInstructions(for: repository))
    }
}
