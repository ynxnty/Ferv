import Foundation

enum MockData {
    static let defaultProfiles: [AgentProfile] = [
        AgentProfile(
            id: "devin-cli",
            name: "Devin CLI",
            binary: "devin",
            model: "swe-2.1",
            badge: "Local agent",
            argsTemplate: "--model {{model}} --permission-mode {{permission_mode}} --prompt-file {{prompt_file}}",
            permissionMode: .normal,
            enabled: true
        )
    ]

    static let templatesEN: [PromptTemplate] = [
        PromptTemplate(id: .issueImplement, target: .issue, label: "Implement Issue", body: """
        Implement Issue #{{id}}: {{title}}

        Description:
        {{description}}

        Requirements:
        - Work on branch `{{branch}}`.
        - Follow repository ADRs and run `ael check` plus relevant unit tests before finishing.
        """),
        PromptTemplate(id: .issueCustom, target: .issue, label: "Custom", body: "Issue #{{id}}: {{title}}\n\n"),
        PromptTemplate(id: .prReview, target: .pr, label: "Address Review", body: """
        Address review feedback on PR #{{id}} ({{branch}} -> {{target_branch}}): {{title}}

        Latest Review Comment:
        {{latest_review}}

        Instructions:
        - Keep edits strictly scoped to the requested feedback.
        - Run `ael check` and tests for all modified modules.
        """),
        PromptTemplate(id: .prCI, target: .pr, label: "Fix CI / ael check", body: """
        Investigate and fix CI / architecture check failures on PR #{{id}} ({{branch}}).
        Current CI status: {{ci_summary}}

        Instructions:
        - Reproduce locally with `ael check` and the test suite.
        - Apply minimal fixes without altering unrelated behavior.
        """),
        PromptTemplate(id: .prRebase, target: .pr, label: "Rebase & Conflicts", body: """
        Rebase branch `{{branch}}` onto `origin/{{target_branch}}` for PR #{{id}} and resolve any merge conflicts cleanly.
        Verify with `ael check` and unit tests afterward.
        """),
        PromptTemplate(id: .prCustom, target: .pr, label: "Custom", body: "PR #{{id}} ({{branch}} -> {{target_branch}}): {{title}}\n\n"),
    ]

    static let templatesJA: [PromptTemplate] = [
        PromptTemplate(id: .issueImplement, target: .issue, label: "Issueを実装", body: """
        Issue #{{id}}を実装してください: {{title}}

        説明:
        {{description}}

        要件:
        - ブランチ `{{branch}}` で作業してください。
        - リポジトリのADRに従い、`ael check` と関連するユニットテストを実行してから完了してください。
        """),
        PromptTemplate(id: .issueCustom, target: .issue, label: "カスタム", body: "Issue #{{id}}: {{title}}\n\n"),
        PromptTemplate(id: .prReview, target: .pr, label: "レビューに対応", body: """
        PR #{{id}}（{{branch}} -> {{target_branch}}）のレビュー指摘に対応してください: {{title}}

        最新のレビューコメント:
        {{latest_review}}

        指示:
        - 変更は指摘された内容に限定してください。
        - 変更したモジュールについて `ael check` とテストを実行してください。
        """),
        PromptTemplate(id: .prCI, target: .pr, label: "CI / ael checkを修正", body: """
        PR #{{id}}（{{branch}}）のCI／アーキテクチャチェックの失敗を調査して修正してください。
        現在のCI状態: {{ci_summary}}

        指示:
        - `ael check` とテストスイートでローカル再現してください。
        - 無関係な動作を変えず、最小限の修正を行ってください。
        """),
        PromptTemplate(id: .prRebase, target: .pr, label: "Rebase・コンフリクト解消", body: """
        PR #{{id}} のブランチ `{{branch}}` を `origin/{{target_branch}}` にRebaseし、マージコンフリクトをきれいに解消してください。
        完了後に `ael check` とユニットテストで確認してください。
        """),
        PromptTemplate(id: .prCustom, target: .pr, label: "カスタム", body: "PR #{{id}}（{{branch}} -> {{target_branch}}）: {{title}}\n\n"),
    ]

    static let templatesByLanguage: [Language: [PromptTemplate]] = [.en: templatesEN, .ja: templatesJA]

    static let repos: [Repo] = [
        Repo(id: "web-app", name: "web-app", fullName: "acme-corp/web-app", defaultBranch: "main", localPath: "~/dev/web-app"),
        Repo(id: "api-server", name: "api-server", fullName: "acme-corp/api-server", defaultBranch: "main", localPath: "~/dev/api-server"),
        Repo(id: "design-system", name: "design-system", fullName: "acme-corp/design-system", defaultBranch: "main", localPath: "~/dev/design-system"),
    ]

    static let allLabels = ["auth", "bug", "feature", "infra", "ui", "billing"]

    static let items: [WorkItem] = [
        WorkItem(
            id: 412, type: .pr, repoId: "web-app",
            title: "Refactor auth middleware to standard JWT validation",
            description: "Migrates legacy express-jwt middleware to jose-based validation with Redis revocation list caching and unified auth context across edge and API routes.",
            state: .open, stage: .ready, author: "alexrivera", authorInitials: "AR",
            createdAt: "3h ago", updatedAt: "30m ago",
            sourceBranch: "refactor/auth-middleware", targetBranch: "main",
            labels: ["auth", "infra"], ciStatus: .passed, ciSummary: "3/3 checks passed",
            reviewers: [
                Reviewer(name: "sarah_k", initials: "SK", status: .approved),
                Reviewer(name: "marcus_v", initials: "MV", status: .pending),
            ],
            assignees: [Person(name: "alexrivera", initials: "AR")],
            milestone: "v2.4.0-beta", linkedIssues: ["#328"],
            checklist: [
                ChecklistItem(text: "Verified token rotation on staging", done: true),
                ChecklistItem(text: "Added unit tests for expired & revoked tokens", done: true),
                ChecklistItem(text: "Updated internal auth documentation", done: false),
            ],
            comments: [
                Comment(id: "c1", author: "sarah_k", initials: "SK", role: "Reviewer", body: "Looks solid. Verified performance on staging. Let us make sure the Redis cache TTL matches token expiration.", createdAt: "2h ago"),
                Comment(id: "c2", author: "alexrivera", initials: "AR", role: "Author", body: "Updated the TTL in config/auth.ts to 15m to match access token expiration.", createdAt: "1h ago"),
            ],
            commits: [
                Commit(sha: "8f3a1c2", message: "feat(auth): replace express-jwt with jose verify", author: "alexrivera", time: "3h ago"),
                Commit(sha: "4d9e7b0", message: "perf(auth): add Redis revocation cache layer", author: "alexrivera", time: "2h ago"),
                Commit(sha: "1c2f9a8", message: "fix(auth): sync cache TTL with token expiry", author: "alexrivera", time: "1h ago"),
            ],
            files: [
                DiffFile(path: "src/middleware/auth.ts", additions: 14, deletions: 6, lines: [
                    DiffLine(type: .context, oldNum: 12, newNum: 12, content: "export async function verifySession(req: Request) {"),
                    DiffLine(type: .del, oldNum: 13, content: "  const payload = legacyVerify(req.headers.authorization);"),
                    DiffLine(type: .add, newNum: 13, content: "  const token = extractBearerToken(req.headers.authorization);"),
                    DiffLine(type: .add, newNum: 14, content: "  if (await redis.sismember(\"revoked_tokens\", token)) throw new AuthError();"),
                    DiffLine(type: .add, newNum: 15, content: "  const { payload } = await jwtVerify(token, JWKS);"),
                    DiffLine(type: .context, oldNum: 14, newNum: 16, content: "  return payload;"),
                    DiffLine(type: .context, oldNum: 15, newNum: 17, content: "}"),
                ]),
            ]
        ),
        WorkItem(
            id: 411, type: .pr, repoId: "web-app",
            title: "Fix memory leak in WebSocket reconnect handler",
            description: "Cleans up orphaned event listeners when the dashboard socket reconnects after network drops.",
            state: .open, stage: .inReview, author: "sarah_k", authorInitials: "SK",
            createdAt: "1d ago", updatedAt: "2h ago",
            sourceBranch: "fix/ws-leak", targetBranch: "main",
            labels: ["bug", "ui"], ciStatus: .running, ciSummary: "2/3 checks running",
            reviewers: [Reviewer(name: "alexrivera", initials: "AR", status: .pending)],
            assignees: [Person(name: "sarah_k", initials: "SK")],
            milestone: "v2.4.0-beta",
            comments: [
                Comment(id: "c3", author: "joshua_d", initials: "JD", body: "Heap snapshots look much flatter after 20 reconnect cycles.", createdAt: "4h ago"),
            ],
            commits: [
                Commit(sha: "9b12e4a", message: "fix(ws): remove previous listeners before re-subscribing", author: "sarah_k", time: "1d ago"),
            ],
            files: [
                DiffFile(path: "src/lib/socket.ts", additions: 5, deletions: 1, lines: [
                    DiffLine(type: .context, oldNum: 41, newNum: 41, content: "  connect() {"),
                    DiffLine(type: .add, newNum: 42, content: "    this.cleanupListeners();"),
                    DiffLine(type: .context, oldNum: 42, newNum: 43, content: "    this.ws = new WebSocket(this.url);"),
                ]),
            ]
        ),
        WorkItem(
            id: 405, type: .issue, repoId: "web-app",
            title: "Auth token expires silently on Mobile Safari background tabs",
            description: "When Safari suspends background tabs for >15 minutes, the refresh timer does not fire until the next failed API request.",
            state: .open, stage: .open, author: "elena_p", authorInitials: "EP",
            createdAt: "2d ago", updatedAt: "5h ago",
            labels: ["bug", "auth"], ciStatus: .none,
            reviewers: [], assignees: [Person(name: "alexrivera", initials: "AR")],
            milestone: "v2.4.0-beta",
            comments: [
                Comment(id: "c5", author: "alexrivera", initials: "AR", body: "Reproduced on iOS 18. We should trigger a silent refresh on visibilitychange.", createdAt: "5h ago"),
            ],
            commits: [], files: []
        ),
        WorkItem(
            id: 408, type: .pr, repoId: "api-server",
            title: "Add Stripe billing webhook endpoint and subscription sync",
            description: "Implements signature verification and idempotent handling for invoice.paid and customer.subscription.updated events.",
            state: .open, stage: .changesRequested, author: "joshua_d", authorInitials: "JD",
            createdAt: "3d ago", updatedAt: "12h ago",
            sourceBranch: "feat/stripe-webhooks", targetBranch: "main",
            labels: ["feature", "billing"], ciStatus: .failed, ciSummary: "1/4 checks failed",
            reviewers: [Reviewer(name: "marcus_v", initials: "MV", status: .changesRequested)],
            assignees: [Person(name: "joshua_d", initials: "JD")],
            milestone: "v2.5.0",
            comments: [
                Comment(id: "c4", author: "marcus_v", initials: "MV", role: "Reviewer", body: "Please wrap the subscription upsert in a DB transaction so partial failures do not leave stale seat counts.", createdAt: "12h ago"),
            ],
            commits: [
                Commit(sha: "7a0c3d1", message: "feat(billing): add webhook controller and signature check", author: "joshua_d", time: "3d ago"),
            ],
            files: []
        ),
        WorkItem(
            id: 394, type: .issue, repoId: "api-server",
            title: "Docker build fails intermittently on arm64 runners",
            description: "Native sharp bindings occasionally fail to compile during multi-arch builds when cache is cold.",
            state: .open, stage: .open, author: "james_t", authorInitials: "JT",
            createdAt: "4d ago", updatedAt: "1d ago",
            labels: ["infra", "bug"], ciStatus: .none,
            reviewers: [], assignees: [], comments: [], commits: [], files: []
        ),
        WorkItem(
            id: 399, type: .pr, repoId: "design-system",
            title: "Add keyboard navigation and focus ring tokens to Command component",
            description: "Ensures consistent monochrome focus rings and roving tabindex behavior across light and dark modes.",
            state: .open, stage: .inReview, author: "marcus_v", authorInitials: "MV",
            createdAt: "2d ago", updatedAt: "6h ago",
            sourceBranch: "ui/command-a11y", targetBranch: "main",
            labels: ["ui", "feature"], ciStatus: .passed, ciSummary: "4/4 checks passed",
            reviewers: [Reviewer(name: "sarah_k", initials: "SK", status: .pending)],
            assignees: [Person(name: "marcus_v", initials: "MV")],
            comments: [],
            commits: [
                Commit(sha: "2e8b4f9", message: "feat(ui): add roving tabindex to CommandList", author: "marcus_v", time: "2d ago"),
            ],
            files: []
        ),
        WorkItem(
            id: 388, type: .pr, repoId: "design-system",
            title: "Migrate theme tokens to CSS variables for zero-flash dark mode",
            description: "Replaces runtime JS theme injection with pure CSS custom properties.",
            state: .merged, stage: .ready, author: "sarah_k", authorInitials: "SK",
            createdAt: "6d ago", updatedAt: "3d ago",
            sourceBranch: "refactor/css-vars", targetBranch: "main",
            labels: ["ui", "infra"], ciStatus: .passed, ciSummary: "4/4 checks passed",
            reviewers: [Reviewer(name: "alexrivera", initials: "AR", status: .approved)],
            assignees: [Person(name: "sarah_k", initials: "SK")],
            comments: [], commits: [], files: []
        ),
    ]
}
