import DesignSystem
import Domain
import SwiftUI

/// Shows what a Session has committed and creates a pull request from it.
public struct PullRequestSheet: View {
    @Bindable private var model: PullRequestModel
    @Environment(\.dismiss) private var dismiss
    private let onCreated: (WorkItemID) -> Void

    public init(model: PullRequestModel, onCreated: @escaping (WorkItemID) -> Void) {
        self.model = model
        self.onCreated = onCreated
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                form.frame(width: 340)
                Divider()
                changes.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            footer
        }
        .frame(minWidth: 900, idealWidth: 1040, minHeight: 560, idealHeight: 680)
        .background(Palette.surface)
        .interactiveDismissDisabled(model.isSubmitting)
        .task { await model.load() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(model.translate("Create Pull Request")).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
            if let branch = model.changes?.branch {
                BranchFlow(source: branch, target: model.target, size: 11).foregroundStyle(Palette.textSecondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let existing = model.existing {
                    note("info.circle", model.translate(
                        "Pull request #{{number}} already exists for this branch. New commits will be added to it.", ["number": existing]
                    ), Palette.textSecondary)
                } else {
                    field("Merge into") {
                        Picker("", selection: Binding(get: { model.target }, set: { target in Task { await model.setTarget(target) } })) {
                            ForEach(model.branches?.names ?? [model.target], id: \.self) { Text(verbatim: $0).tag($0) }
                        }
                        .labelsHidden()
                    }
                    if !model.linksTheIssue {
                        note("link", model.translate("GitHub links the issue only when merging into the default branch."), Palette.warningText)
                    }
                    field("Title") { TextField("", text: $model.title).fieldStyle() }
                    field("Description") { PromptEditor(text: $model.body, minHeight: 180, mono: false) }
                }
                if let files = model.changes?.uncommittedFiles, !files.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        note("exclamationmark.triangle", model.translate(
                            "{{count}} uncommitted changes will not be included.", ["count": files.count]
                        ), Palette.warningText)
                        Text(files.prefix(8).joined(separator: "\n") + (files.count > 8 ? "\n…" : ""))
                            .font(.mono(10)).foregroundStyle(Palette.textMuted).textSelection(.enabled)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Palette.warningBg))
                }
            }
            .padding(20)
        }
        .disabled(model.isSubmitting)
    }

    private func field(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionLabel(text: model.translate(label))
            content()
        }
    }

    private func note(_ icon: String, _ text: String, _ color: Color) -> some View {
        Label(text, systemImage: icon).font(.ui(11)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var changes: some View {
        if let changes = model.changes {
            if changes.commits.isEmpty {
                VStack(spacing: 6) {
                    Text(model.translate("There are no commits yet.")).font(.ui(13, .medium)).foregroundStyle(Palette.textStrong)
                    Text(model.translate("Ask the agent to commit its work first.")).font(.ui(12)).foregroundStyle(Palette.textMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        SectionLabel(text: model.translate("Commits") + " (\(changes.commits.count))", size: 11)
                        ForEach(changes.commits) { commit in
                            HStack(spacing: 10) {
                                Text(verbatim: commit.shortSHA).font(.mono(11)).foregroundStyle(Palette.textMuted)
                                Text(commit.summary).font(.ui(12)).foregroundStyle(Palette.textStrong).lineLimit(1)
                            }
                            .help(commit.message)
                        }
                        SectionLabel(text: model.translate("Files Changed") + " (\(changes.files.count))", size: 11).padding(.top, 6)
                        ForEach(changes.files) { file in
                            DiffCard(
                                path: file.path, additions: file.additions, deletions: file.deletions, rows: file.rows,
                                showLabel: model.translate("Show diff"),
                                noDiffLabel: model.translate("There is no text diff for this file.")
                            )
                        }
                    }
                    .padding(20)
                }
            }
        } else if model.isLoading {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let failure = model.failure {
                Text(failure).font(.ui(11)).foregroundStyle(Palette.danger).textSelection(.enabled).lineLimit(3).help(failure)
                if model.changes == nil {
                    Button(model.translate("Try again")) { Task { await model.load() } }
                        .buttonStyle(SecondaryButtonStyle(size: .small))
                }
            }
            Spacer()
            Button(model.translate("Cancel")) { dismiss() }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
                .disabled(model.isSubmitting)
            Button {
                Task {
                    guard let id = await model.submit() else { return }
                    dismiss()
                    onCreated(id)
                }
            } label: {
                HStack(spacing: 6) {
                    if model.isSubmitting { ProgressView().controlSize(.mini) }
                    Text(model.translate(model.existing == nil ? "Push and create" : "Push commits"))
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!model.canSubmit)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Palette.surfaceMuted)
    }
}

/// Opens the pull request sheet for an item's Session.
public struct CreatePullRequestButton: View {
    @Environment(SessionModel.self) private var model
    private let record: SessionRecord
    private let isOffline: Bool
    private let open: (SessionRecord) -> Void

    public init(record: SessionRecord, isOffline: Bool, open: @escaping (SessionRecord) -> Void) {
        self.record = record
        self.isOffline = isOffline
        self.open = open
    }

    public var body: some View {
        Button { open(record) } label: {
            Label(model.translate("Create PR"), systemImage: "arrow.triangle.pull")
        }
        .buttonStyle(SecondaryButtonStyle())
        .disabled(isOffline)
        .help(isOffline ? model.translate("Not available offline.") : model.translate("Review the commits and create a pull request"))
    }
}

extension WorkItemFileDiff {
    /// The lines to show in a `DiffCard`.
    var rows: [DiffRow]? {
        patch.map { patch in
            WorkItemDiffParser.lines(from: patch).map { line in
                let style: DiffRow.Style
                switch line.kind {
                case .hunk: style = .hunk
                case .context: style = .context
                case .addition: style = .addition
                case .deletion: style = .deletion
                }
                return DiffRow(old: line.oldLineNumber, new: line.newLineNumber, text: line.content, style: style)
            }
        }
    }
}
