import Foundation

/// English source strings are the keys; `ja.json` is exported verbatim from the React mock's JA_TEXT table.
enum I18n {
    static let japanese: [String: String] = {
        guard let url = Bundle.module.url(forResource: "ja", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return dict
    }()

    static func translate(_ language: Language, _ text: String, _ vars: [String: CustomStringConvertible] = [:]) -> String {
        var result = language == .ja ? (japanese[text] ?? text) : text
        for (key, value) in vars {
            result = result.replacingOccurrences(of: "{{\(key)}}", with: value.description)
        }
        return result
    }
}

enum Formatting {
    static func renderPromptTemplate(_ body: String, item: WorkItem, branch: String, language: Language) -> String {
        let latestReview = item.comments.last(where: { $0.role == "Reviewer" })?.body
            ?? item.comments.last?.body
            ?? I18n.translate(language, "No review comments yet. Inspect the PR diff and verify compliance with repository rules.")
        return body
            .replacingOccurrences(of: "{{id}}", with: String(item.id))
            .replacingOccurrences(of: "{{title}}", with: item.title)
            .replacingOccurrences(of: "{{description}}", with: item.description)
            .replacingOccurrences(of: "{{branch}}", with: branch)
            .replacingOccurrences(of: "{{target_branch}}", with: item.targetBranch ?? "main")
            .replacingOccurrences(of: "{{ci_summary}}", with: item.ciSummary ?? item.ciStatus.rawValue)
            .replacingOccurrences(of: "{{latest_review}}", with: latestReview)
    }

    static func buildCliCommand(_ profile: AgentProfile, promptFile: String) -> String {
        let args = profile.argsTemplate
            .replacingOccurrences(of: "{{model}}", with: profile.model)
            .replacingOccurrences(of: "{{permission_mode}}", with: profile.permissionMode.rawValue)
            .replacingOccurrences(of: "{{prompt_file}}", with: promptFile)
        return "\(profile.binary) \(args)".trimmingCharacters(in: .whitespaces)
    }

    static func defaultPresetId(for item: WorkItem) -> PresetId {
        if item.type == .issue { return .issueImplement }
        if item.ciStatus == .failed { return .prCI }
        return .prReview
    }
}
