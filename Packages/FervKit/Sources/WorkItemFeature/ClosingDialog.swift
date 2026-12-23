import DesignSystem
import Domain
import SwiftUI

extension MergeMethod {
    /// English source string, translated by the UI.
    var title: String {
        switch self {
        case .merge: return "Create a merge commit"
        case .squash: return "Squash and merge"
        case .rebase: return "Rebase and merge"
        }
    }
}

extension MergeBlocker {
    /// English source string, translated by the UI.
    var reason: String {
        switch self {
        case .conflicts: return "This pull request has conflicts with the target branch."
        case .draft: return "This pull request is still a draft."
        case .behind: return "The branch must be updated with the latest changes of the target branch first."
        case .reviewRequired: return "The branch rules require an approving review."
        case .changesRequested: return "A reviewer has requested changes."
        case .rules: return "The branch rules on GitHub do not allow merging yet, for example because a required check has not passed."
        }
    }
}

/// Confirms merging or closing, and says what happens to local work.
public struct ClosingDialog: View {
    @Bindable private var model: ClosingModel
    @Environment(\.dismiss) private var dismiss
    private let onClosed: (ClosingModel) -> Void

    public init(model: ClosingModel, onClosed: @escaping (ClosingModel) -> Void) {
        self.model = model
        self.onClosed = onClosed
    }

    private var merges: Bool { model.action == .merge }
    private var interrupts: Bool {
        model.endsSession && model.localWork.liveSession.map { $0 != .completed && $0 != .ready } ?? false
    }

    public var body: some View {
        DialogLayout(
            icon: interrupts ? "exclamationmark.triangle" : (merges ? "arrow.triangle.merge" : "checkmark"),
            tone: interrupts ? .danger : (model.localWork.hasDraft || model.endsSession ? .warning : .neutral),
            title: model.translate(merges ? "Merge #{{id}}?" : "Close #{{id}}?", ["id": model.item.id.number]),
            message: model.item.title
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if merges { mergeDetails }
                Text(model.translate(consequence)).foregroundStyle(Palette.textSecondary)
                if model.endsSession, let owner = model.localWork.sessionItem {
                    note(model.translate(
                        interrupts ? "The session of #{{id}} is still working. It will be ended." : "The session of #{{id}} will be ended.",
                        ["id": owner.number]
                    ), interrupts ? Palette.danger : Palette.warningText)
                }
                if model.localWork.hasDraft { note(model.translate("The unsent draft will be discarded."), Palette.warningText) }
                if let worktree = model.localWork.worktree {
                    Toggle(isOn: $model.removesWorktree) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.translate("Also remove the worktree"))
                            Text(verbatim: worktree.path).font(.mono(10)).foregroundStyle(Palette.textMuted)
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                if let failure = model.failure {
                    Text(failure).foregroundStyle(Palette.danger).textSelection(.enabled)
                }
            }
            .font(.ui(12))
            .fixedSize(horizontal: false, vertical: true)
        } actions: {
            Button(model.translate("Cancel")) { dismiss() }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
                .disabled(model.isSubmitting)
            Button {
                Task {
                    guard await model.submit() else { return }
                    dismiss()
                    onClosed(model)
                }
            } label: {
                HStack(spacing: 6) {
                    if model.isSubmitting { ProgressView().controlSize(.mini) }
                    Text(model.translate(confirmLabel))
                }
            }
            .buttonStyle(PrimaryButtonStyle(destructive: interrupts))
            .disabled(!model.canSubmit)
        }
        .interactiveDismissDisabled(model.isSubmitting)
        .task { await model.load() }
    }

    private var confirmLabel: String {
        if merges { return "Merge" }
        return model.item.kind == .issue ? "Close issue" : "Close without merging"
    }

    private var consequence: String {
        if merges { return "This pull request will be merged and cannot be reopened." }
        return model.item.kind == .issue
            ? "This issue will be marked as closed. You can reopen it later."
            : "This pull request will be closed without merging. You can reopen it later."
    }

    @ViewBuilder
    private var mergeDetails: some View {
        if let source = model.item.sourceBranch, let target = model.item.targetBranch {
            BranchFlow(source: source, target: target, size: 11).foregroundStyle(Palette.textSecondary)
        }
        if let options = model.options {
            if let blocker = options.blocker {
                note(model.translate(blocker.reason), Palette.danger)
            } else if options.methods.isEmpty {
                note(model.translate("This repository allows no merge method."), Palette.danger)
            } else {
                Picker("", selection: $model.method) {
                    ForEach(options.methods) { Text(model.translate($0.title)).tag(Optional($0)) }
                }
                .labelsHidden()
                .fixedSize()
            }
        } else if model.failure == nil {
            ProgressView().controlSize(.small)
        }
        if model.hasNewCommits {
            note(model.translate("New commits were pushed since you opened this pull request. Check them before merging."), Palette.warningText)
        }
        if model.item.ciStatus == .failed {
            note(model.translate("CI is failing: {{checks}}", ["checks": failedChecks]), Palette.warningText)
        } else if model.item.ciStatus == .running {
            note(model.translate("CI is still running."), Palette.warningText)
        }
    }

    private var failedChecks: String {
        model.item.checks.filter { $0.status == .failed }.map(\.name).joined(separator: ", ")
    }

    private func note(_ text: String, _ color: Color) -> some View {
        Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(color)
    }
}

/// Merges, closes, or reopens the item in the header.
struct ClosingButtons: View {
    @Environment(WorkItemModel.self) private var model
    @Environment(\.workItemSlots) private var slots
    let item: WorkItemDetail

    var body: some View {
        Group {
            switch (item.kind, item.state) {
            case (.pullRequest, .open):
                Menu {
                    Button(model.translate("Close without merging")) { slots.close(item, .close) }
                } label: {
                    Label(model.translate("Merge"), systemImage: "arrow.triangle.merge")
                } primaryAction: {
                    slots.close(item, .merge)
                }
                .menuStyle(.button)
                .buttonStyle(.borderedProminent)
                .tint(Palette.primary)
                .controlSize(.large)
                .fixedSize()
            case (.issue, .open):
                Button { slots.close(item, .close) } label: {
                    Label(model.translate("Close issue"), systemImage: "checkmark")
                }
                .buttonStyle(PrimaryButtonStyle())
            case (_, .closed):
                Button(model.translate("Reopen")) { Task { await model.reopen(item.id) } }
                    .buttonStyle(SecondaryButtonStyle())
            case (_, .merged):
                EmptyView()
            }
        }
        .disabled(!model.canChange(item.id))
        .help(model.isOffline ? model.translate("Not available offline.") : "")
    }
}
