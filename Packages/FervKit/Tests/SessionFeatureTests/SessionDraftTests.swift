import Domain
import Foundation
import SessionFeature
import Testing

final class InMemoryDraftStore: SessionDraftStore {
    var drafts: [SessionDraft] = []
    func load() -> [SessionDraft] { drafts }
    func save(_ drafts: [SessionDraft]) { self.drafts = drafts }
}

func makeIssue(number: Int = 4, state: WorkItemState = .open) -> WorkItemDetail {
    WorkItemDetail(
        id: WorkItemID(repository: "acme/web", number: number), kind: .issue, title: "Crash", state: state, author: "alice", body: "It crashes",
        createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0)
    )
}

@MainActor
private struct Fixture {
    let git = FakeWorktrees()
    let store = InMemoryDraftStore()
    let worktrees: WorktreeModel
    let model: SessionModel

    init(settings: Settings = Settings()) {
        worktrees = WorktreeModel(git: git, store: InMemoryWorktreeStore())
        model = SessionModel(settings: settings, worktrees: worktrees, git: git, agent: FakeAgent(), draftStore: store,
            recordStore: InMemoryRecordStore())
    }

    var draft: SessionDraft? { model.drafts[item] }
}

@MainActor
@Test func assigningOpensADraftWithTheRepositoryInstructions() async throws {
    let fixture = Fixture(settings: Settings(repositoryInstructions: ["acme/web": "Use pnpm."]))

    await fixture.model.openDraft(for: makeIssue(), in: web)

    let draft = try #require(fixture.draft)
    #expect(draft.branch == "feat/issue-4")
    #expect(draft.reusedWorktreePath == nil)
    #expect(draft.preset == .issueImplement)
    #expect(draft.prompt.contains("Implement Issue #4: Crash"))
    #expect(draft.prompt.hasSuffix("Use pnpm."))
    #expect(fixture.model.runBlocker(for: draft, in: web) == nil)
}

@MainActor
@Test func closedIssuesCannotBeAssigned() async {
    let fixture = Fixture()
    await fixture.model.openDraft(for: makeIssue(state: .closed), in: web)
    #expect(fixture.draft == nil)
}

@MainActor
@Test func onlyUntouchedDraftsFollowTheLanguage() async throws {
    let fixture = Fixture()
    await fixture.model.openDraft(for: makeIssue(), in: web)

    fixture.model.settings.language = .ja
    #expect(fixture.draft?.prompt.contains("実装してください") == true)

    fixture.model.setPrompt("My own words", for: item)
    fixture.model.settings.language = .en
    #expect(fixture.draft?.prompt == "My own words")

    // Assigning again returns to the same draft.
    await fixture.model.openDraft(for: makeIssue(), in: web)
    #expect(fixture.draft?.prompt == "My own words")

    fixture.model.selectPreset(.issueCustom, for: item)
    #expect(fixture.draft?.prompt == "Issue #4: Crash\n\n")
}

@MainActor
@Test func thePromptFollowsTheBranchName() async {
    let fixture = Fixture()
    await fixture.model.openDraft(for: makeIssue(), in: web)

    fixture.model.setBranch("fix/crash", for: item)
    #expect(fixture.draft?.prompt.contains("`fix/crash`") == true)

    // Typing passes through names that the user's own text mentions as well.
    fixture.model.setPrompt("On `fix/crash`, rebase onto `main`", for: item)
    for name in ["", "main", "main-fix"] { fixture.model.setBranch(name, for: item) }
    #expect(fixture.draft?.prompt == "On `fix/crash`, rebase onto `main`")
    fixture.model.finishBranch(for: item)
    #expect(fixture.draft?.prompt == "On `main-fix`, rebase onto `main`")
}

@MainActor
@Test func conflictsAndEmptyFieldsBlockRunning() async throws {
    let fixture = Fixture()
    await fixture.git.set(branches: ["main", "feat/issue-4"])
    _ = try await fixture.worktrees.create(
        for: WorkItemID(repository: "acme/web", number: 9), named: "issue-9", branch: "feat/issue-4-2", in: web
    )
    await fixture.model.openDraft(for: makeIssue(), in: web)
    let blocker = { fixture.model.runBlocker(for: fixture.draft!, in: web) }

    #expect(fixture.draft?.branch == "feat/issue-4-3")
    #expect(blocker() == nil)

    fixture.model.setBranch("main", for: item)
    #expect(blocker() == .branchExists)
    fixture.model.setBranch("feat/issue-4-2", for: item)
    #expect(blocker() == .usedByWorktree)
    fixture.model.setBranch(" ", for: item)
    #expect(blocker() == .emptyBranch)
    fixture.model.setPrompt(" \n", for: item)
    #expect(blocker() == .emptyPrompt)
}

@MainActor
@Test func aSavedWorktreeIsReusedUnlessANewBranchIsChosen() async throws {
    let fixture = Fixture()
    let saved = try await fixture.worktrees.create(for: item, named: "issue-4", branch: "feat/issue-4", in: web)
    await fixture.model.openDraft(for: makeIssue(), in: web)

    #expect(fixture.draft?.reusedWorktreePath == saved.path)
    #expect(fixture.draft?.branch == "feat/issue-4")
    #expect(fixture.model.runBlocker(for: fixture.draft!, in: web) == nil)

    fixture.model.reuseWorktree(nil, for: item, in: web)
    #expect(fixture.draft?.branch == "feat/issue-4-2")
    #expect(fixture.draft?.prompt.contains("`feat/issue-4-2`") == true)

    fixture.model.reuseWorktree(saved, for: item, in: web)
    await fixture.worktrees.requestRemoval(of: saved, in: web)
    fixture.model.dropMissingWorktrees(in: web)
    #expect(fixture.draft?.reusedWorktreePath == nil)
}

@MainActor
@Test func draftsSurviveRestarts() async {
    let fixture = Fixture()
    await fixture.model.openDraft(for: makeIssue(), in: web)
    fixture.model.setPrompt("Kept", for: item)

    let restarted = SessionModel(
        settings: Settings(language: .ja), worktrees: fixture.worktrees, git: fixture.git,
        agent: FakeAgent(), draftStore: fixture.store, recordStore: InMemoryRecordStore()
    )
    #expect(restarted.drafts[item]?.prompt == "Kept")

    restarted.discardDraft(item)
    #expect(fixture.store.drafts.isEmpty)
}
