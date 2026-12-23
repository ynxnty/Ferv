import Domain
import Foundation
import Persistence
import Testing

@Test func savedWorktreesRoundTrip() {
    let suite = "ferv.worktree-tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let worktree = SavedWorktree(
        itemID: WorkItemID(repository: "acme/web", number: 4), path: "/tmp/web/.worktrees/issue-4", branch: "feat/issue-4",
        createdAt: Date(timeIntervalSince1970: 100)
    )

    UserDefaultsWorktreeStore(defaults: defaults).save([worktree])

    #expect(UserDefaultsWorktreeStore(defaults: defaults).load() == [worktree])
}

@Test func sessionDraftsRoundTrip() {
    let suite = "ferv.draft-tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let draft = SessionDraft(
        itemID: WorkItemID(repository: "acme/web", number: 4), kind: .issue, profile: .devinCLI, branch: "feat/issue-4",
        preset: .issueImplement, prompt: "Edited", isPromptEdited: true,
        input: PromptInput(id: 4, title: "T", description: "D", branch: "b", targetBranch: "", ciSummary: "", latestReview: "")
    )

    UserDefaultsSessionDraftStore(defaults: defaults).save([draft])

    #expect(UserDefaultsSessionDraftStore(defaults: defaults).load() == [draft])
}

@Test func stagesAndMergeMethodsRoundTrip() {
    let suite = "ferv.stage-tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let id = WorkItemID(repository: "acme/web", number: 4)

    UserDefaultsStageStore(defaults: defaults).save([id: .ready])
    #expect(UserDefaultsStageStore(defaults: defaults).load() == [id: .ready])

    UserDefaultsMergeMethodStore(defaults: defaults).save(.squash, for: "Acme/Web")
    #expect(UserDefaultsMergeMethodStore(defaults: defaults).method(for: "acme/web") == .squash)
    #expect(UserDefaultsMergeMethodStore(defaults: defaults).method(for: "acme/api") == nil)
}
