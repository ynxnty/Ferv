import DesignSystem
import Domain
import SwiftUI

/// The Session tab of an item's details: the draft, the terminal, or an invitation to assign.
public struct SessionTab: View {
    @Environment(SessionModel.self) private var model
    private let item: WorkItemDetail
    private let repository: Repository
    private let openSettings: () -> Void

    public init(item: WorkItemDetail, repository: Repository, openSettings: @escaping () -> Void) {
        self.item = item
        self.repository = repository
        self.openSettings = openSettings
    }

    public var body: some View {
        Group {
            if item.state.isOpen, let draft = model.drafts[item.id] {
                if let session = model.sessions[item.id], session.isLive {
                    VStack(spacing: 10) {
                        PillSegment(
                            options: [
                                PillOption(false, model.translate("New draft")), PillOption(true, model.translate("Running session")),
                            ],
                            selection: Binding(
                                get: { model.sessionsInFront.contains(item.id) },
                                set: { model.showSession($0, for: item.id) }
                            )
                        )
                        if model.sessionsInFront.contains(item.id) {
                            TerminalPane(session: session)
                        } else {
                            DraftComposer(draft: draft, repository: repository, openSettings: openSettings)
                        }
                    }
                } else {
                    DraftComposer(draft: draft, repository: repository, openSettings: openSettings)
                }
            } else if let session = model.sessions[item.id] {
                TerminalPane(session: session)
            } else if let record = model.records[item.id] {
                StoppedSessionView(record: record)
            } else if !item.state.isOpen {
                closedState
            } else if let blocker = model.assignmentBlocker(for: item) {
                VStack(spacing: 12) {
                    icon
                    Text(blocker).font(.ui(13, .medium)).foregroundStyle(Palette.textStrong)
                }
            } else {
                emptyState
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.surfaceMuted.opacity(0.5))
        .task(id: item.id) {
            await model.refreshBranches(in: repository)
            model.dropMissingWorktrees(in: repository)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            icon
            Text(model.translate("No session assigned")).font(.ui(13, .medium)).foregroundStyle(Palette.textStrong)
            Button(model.translate("Assign")) { Task { await model.openDraft(for: item, in: repository) } }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    private var closedState: some View {
        VStack(spacing: 12) {
            icon
            Text(model.translate(closedTitle)).font(.ui(13, .medium)).foregroundStyle(Palette.textStrong)
            if item.state == .closed {
                Text(model.translate("Reopen to assign a session.")).font(.ui(12)).foregroundStyle(Palette.textMuted)
            }
        }
    }

    private var closedTitle: String {
        if item.state == .merged { return "Pull request is merged" }
        return item.kind == .pullRequest ? "Pull request is closed" : "Issue is closed"
    }

    private var icon: some View {
        Image(systemName: "terminal")
            .font(.ui(14))
            .foregroundStyle(Palette.onPrimary)
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 8).fill(Palette.primary))
    }
}

/// Assigns with the default CLI Profile, or with one chosen from the menu.
public struct AssignButton: View {
    @Environment(SessionModel.self) private var model
    private let item: WorkItemDetail
    private let repository: Repository
    private let openSettings: () -> Void
    private let onAssign: () -> Void

    public init(
        item: WorkItemDetail, repository: Repository, openSettings: @escaping () -> Void, onAssign: @escaping () -> Void
    ) {
        self.item = item
        self.repository = repository
        self.openSettings = openSettings
        self.onAssign = onAssign
    }

    public var body: some View {
        if item.state.isOpen {
            Menu {
                Section(model.translate("Prepare Prompt With")) {
                    ForEach(model.selectableProfiles, id: \.permissionMode) { profile in
                        Button { assign(profile) } label: {
                            Text(verbatim: "\(profile.name) · \(profile.model)")
                            Text(model.translate(profile.permissionMode.label))
                        }
                    }
                }
                Divider()
                Button(action: openSettings) {
                    Label(model.translate("Configure Profiles & Templates..."), systemImage: "slider.horizontal.3")
                }
            } label: {
                Text(model.translate(model.status(of: item.id) == nil ? "Assign" : "Re-assign"))
            } primaryAction: {
                assign(nil)
            }
            .menuStyle(.button)
            .controlSize(.large)
            .fixedSize()
            .disabled(model.assignmentBlocker(for: item) != nil)
            .help(model.assignmentBlocker(for: item) ?? model.translate("Choose CLI profile"))
        }
    }

    private func assign(_ profile: CLIProfile?) {
        onAssign()
        Task { await model.openDraft(for: item, in: repository, profile: profile) }
    }
}
