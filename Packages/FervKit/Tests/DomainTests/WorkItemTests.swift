import Domain
import Foundation
import Testing

@Test func avatarInitialsComeFromTheLogin() {
    #expect(WorkItemPerson(login: "alexrivera").initials == "AL")
    #expect(WorkItemPerson(login: "sarah_k").initials == "SK")
    #expect(WorkItemPerson(login: "a.b").initials == "AB")
}

@Test func parsesAddedDeletedAndContextLinesWithNumbers() {
    let patch = """
    @@ -12,4 +12,6 @@
     export async function verifySession(req: Request) {
    -  const payload = legacyVerify(req.headers.authorization);
    +  const token = extractBearerToken(req.headers.authorization);
    +  if (revoked(token)) throw new AuthError();
       return payload;
    """
    let lines = WorkItemDiffParser.lines(from: patch)

    #expect(lines.map(\.kind) == [.hunk, .context, .deletion, .addition, .addition, .context])
    #expect(lines[1].oldLineNumber == 12)
    #expect(lines[1].newLineNumber == 12)
    #expect(lines[2].oldLineNumber == 13)
    #expect(lines[2].newLineNumber == nil)
    #expect(lines[3].oldLineNumber == nil)
    #expect(lines[3].newLineNumber == 13)
    #expect(lines[4].newLineNumber == 14)
    #expect(lines[5].oldLineNumber == 14)
    #expect(lines[5].newLineNumber == 15)
    #expect(lines[3].content == "  const token = extractBearerToken(req.headers.authorization);")
}

@Test func detailSummaryPreservesTheRepositoryAndNumber() {
    let id = WorkItemID(repository: "acme/web", number: 7)
    let detail = WorkItemDetail(
        id: id,
        kind: .pullRequest,
        title: "Fix auth",
        state: .open,
        author: "octocat",
        body: "Body",
        createdAt: Date(timeIntervalSince1970: 100),
        updatedAt: Date(timeIntervalSince1970: 200),
        labels: [WorkItemLabel(name: "bug", color: "ff0000")],
        assignees: [WorkItemPerson(login: "octocat")],
        milestone: "v1",
        linkedItems: [WorkItemReference(repository: "acme/api", number: 3, title: "Related")],
        comments: [WorkItemComment(id: "1", author: "reviewer", body: "LGTM", createdAt: Date(timeIntervalSince1970: 150))],
        sourceBranch: "fix/auth",
        targetBranch: "main"
    )

    let summary = detail.summary

    #expect(summary.id == id)
    #expect(summary.kind == .pullRequest)
    #expect(summary.title == "Fix auth")
    #expect(summary.state == .open)
    #expect(summary.author == "octocat")
    #expect(summary.labels == [WorkItemLabel(name: "bug", color: "ff0000")])
    #expect(summary.updatedAt == Date(timeIntervalSince1970: 200))
    #expect(summary.commentCount == 1)
    #expect(summary.sourceBranch == "fix/auth")
    #expect(summary.targetBranch == "main")
}
