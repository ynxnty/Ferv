/// The built-in templates. They avoid tool-specific commands and ask the agent to
/// follow the repository's conventions and tests and to commit without pushing.
public enum DefaultPromptTemplates {
    public static let templatesEN: [PromptTemplate] = [
        PromptTemplate(id: .issueImplement, target: .issue, label: "Implement Issue", body: """
        Implement Issue #{{id}}: {{title}}

        Description:
        {{description}}

        Requirements:
        - Work on branch `{{branch}}`.
        - Follow the repository's conventions and run its tests before finishing.
        - Commit your changes, but do not push.
        """),
        PromptTemplate(id: .issueCustom, target: .issue, label: "Custom", body: "Issue #{{id}}: {{title}}\n\n"),
        PromptTemplate(id: .prReview, target: .pr, label: "Address Review", body: """
        Address review feedback on PR #{{id}} ({{branch}} -> {{target_branch}}): {{title}}

        Latest Review Comment:
        {{latest_review}}

        Instructions:
        - Keep edits strictly scoped to the requested feedback.
        - Follow the repository's conventions and run tests for all modified modules.
        - Commit your changes, but do not push.
        """),
        PromptTemplate(id: .prCI, target: .pr, label: "Fix CI", body: """
        Investigate and fix CI failures on PR #{{id}} ({{branch}}).
        Current CI status: {{ci_summary}}

        Instructions:
        - Follow the repository's conventions and reproduce locally with its tests.
        - Apply minimal fixes without altering unrelated behavior.
        - Commit your changes, but do not push.
        """),
        PromptTemplate(id: .prRebase, target: .pr, label: "Rebase & Conflicts", body: """
        Rebase branch `{{branch}}` onto `origin/{{target_branch}}` for PR #{{id}} and resolve any merge conflicts cleanly.
        Follow the repository's conventions and run its tests afterward. Commit your changes, but do not push.
        """),
        PromptTemplate(id: .prCustom, target: .pr, label: "Custom", body: "PR #{{id}} ({{branch}} -> {{target_branch}}): {{title}}\n\n"),
    ]

    public static let templatesJA: [PromptTemplate] = [
        PromptTemplate(id: .issueImplement, target: .issue, label: "Issueを実装", body: """
        Issue #{{id}}を実装してください: {{title}}

        説明:
        {{description}}

        要件:
        - ブランチ `{{branch}}` で作業してください。
        - リポジトリの規約に従い、テストを実行してから完了してください。
        - 変更をコミットしてください。ただし push はしないでください。
        """),
        PromptTemplate(id: .issueCustom, target: .issue, label: "カスタム", body: "Issue #{{id}}: {{title}}\n\n"),
        PromptTemplate(id: .prReview, target: .pr, label: "レビューに対応", body: """
        PR #{{id}}（{{branch}} -> {{target_branch}}）のレビュー指摘に対応してください: {{title}}

        最新のレビューコメント:
        {{latest_review}}

        指示:
        - 変更は指摘された内容に限定してください。
        - リポジトリの規約に従い、変更したモジュールのテストを実行してください。
        - 変更をコミットしてください。ただし push はしないでください。
        """),
        PromptTemplate(id: .prCI, target: .pr, label: "CIを修正", body: """
        PR #{{id}}（{{branch}}）のCIの失敗を調査して修正してください。
        現在のCI状態: {{ci_summary}}

        指示:
        - リポジトリの規約に従い、テストでローカル再現してください。
        - 無関係な動作を変えず、最小限の修正を行ってください。
        - 変更をコミットしてください。ただし push はしないでください。
        """),
        PromptTemplate(id: .prRebase, target: .pr, label: "Rebase・コンフリクト解消", body: """
        PR #{{id}} のブランチ `{{branch}}` を `origin/{{target_branch}}` にRebaseし、マージコンフリクトをきれいに解消してください。
        リポジトリの規約に従い、完了後にテストで確認してください。変更をコミットしてください。ただし push はしないでください。
        """),
        PromptTemplate(id: .prCustom, target: .pr, label: "カスタム", body: "PR #{{id}}（{{branch}} -> {{target_branch}}）: {{title}}\n\n"),
    ]

    public static let templatesByLanguage: [Language: [PromptTemplate]] = [
        .en: templatesEN,
        .ja: templatesJA,
    ]

    public static func templates(for language: Language) -> [PromptTemplate] {
        templatesByLanguage[language] ?? templatesEN
    }
}
