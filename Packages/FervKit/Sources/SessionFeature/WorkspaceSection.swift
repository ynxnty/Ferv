import DesignSystem
import Domain
import SwiftUI

/// The worktrees of an item, shown in the metadata sidebar of its details.
public struct WorkspaceSection: View {
    @Environment(WorktreeModel.self) private var model
    @Environment(SessionModel.self) private var sessions
    private let item: WorkItemID
    private let repository: Repository

    public init(item: WorkItemID, repository: Repository) {
        self.item = item
        self.repository = repository
    }

    public var body: some View {
        let worktrees = model.saved(for: item)
        if !worktrees.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: model.translate("Workspace"), icon: "cpu", size: 11)
                ForEach(worktrees) { worktree in
                    card(worktree)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 16)
        }
    }

    private func card(_ worktree: SavedWorktree) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(worktree.path.replacingOccurrences(of: repository.localPath + "/", with: ""))
                .font(.mono(11)).foregroundStyle(Palette.textStrong).textSelection(.enabled)
                .help(worktree.path)
            Label(worktree.branch, systemImage: "arrow.triangle.branch")
                .font(.mono(10)).foregroundStyle(Palette.textMuted).lineLimit(1)
            if let record = sessions.records[worktree.itemID], record.worktree.path == worktree.path,
               let status = sessions.status(of: worktree.itemID) {
                HStack(spacing: 5) {
                    SessionStatusDot(status: status)
                    Text(verbatim: "\(record.profile.name) · \(record.profile.model)")
                }
                .font(.mono(10)).foregroundStyle(Palette.textMuted)
            }
            if let failure = model.removalFailures[worktree.path] {
                Text(failure).font(.ui(11)).foregroundStyle(Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                Task { await model.requestRemoval(of: worktree, in: repository) }
            } label: {
                Label(model.translate("Remove worktree"), systemImage: "trash").font(.ui(11))
            }
            .buttonStyle(DangerLinkStyle())
            .disabled(model.isRemoving(worktree) || sessions.isInUse(worktree))
            .help(sessions.isInUse(worktree) ? model.translate("End the session before removing its worktree.") : "")
            .padding(.top, 2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 6, fill: Palette.surfaceRaised)
    }
}

/// Shows what would be lost before a worktree is removed.
public struct RemoveWorktreeDialog: View {
    @Environment(WorktreeModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let pending: WorktreeModel.PendingRemoval

    public init(pending: WorktreeModel.PendingRemoval) {
        self.pending = pending
    }

    public var body: some View {
        let work = pending.unsavedWork
        DialogLayout(
            icon: "exclamationmark.triangle",
            tone: .danger,
            title: model.translate("Remove this worktree?"),
            message: model.translate(
                work.uncommittedFiles.isEmpty
                    ? "The branch {{branch}} is kept, but its commits exist only on this Mac."
                    : "The branch {{branch}} is kept, but uncommitted changes will be lost.",
                ["branch": pending.worktree.branch]
            )
        ) {
            if !work.uncommittedFiles.isEmpty {
                list(model.translate("Uncommitted changes ({{count}})", ["count": work.uncommittedFiles.count]), work.uncommittedFiles)
            }
            if !work.unpushedCommits.isEmpty {
                list(model.translate("Commits not pushed ({{count}})", ["count": work.unpushedCommits.count]), work.unpushedCommits)
            }
        } actions: {
            Button(model.translate("Cancel")) { dismiss() }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button(model.translate("Remove worktree")) { Task { await model.confirmRemoval() } }
                .buttonStyle(PrimaryButtonStyle(destructive: true))
        }
    }

    private func list(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.ui(11, .semibold)).foregroundStyle(Palette.textStrong)
            ScrollView {
                Text(lines.joined(separator: "\n"))
                    .font(.mono(11)).foregroundStyle(Palette.textSecondary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 120)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .card(radius: 6, fill: Palette.surfaceMuted)
    }
}
