import DesignSystem
import Domain
import SwiftUI

/// Edits a Session draft before it runs.
struct DraftComposer: View {
    @Environment(SessionModel.self) private var model
    let draft: SessionDraft
    let repository: Repository
    let openSettings: () -> Void
    @State private var presetToConfirm: PresetID?
    @FocusState private var branchFocused: Bool

    var body: some View {
        let blocker = model.runBlocker(for: draft, in: repository)

        VStack(spacing: 0) {
            header
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                if let saved = savedWorktree { worktreeChoice(saved) }
                HStack(alignment: .top, spacing: 12) {
                    profileFields.frame(maxWidth: .infinity, alignment: .leading)
                    branchField(blocker).frame(maxWidth: .infinity, alignment: .leading)
                }
                presets
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            promptEditor
            Divider()
            footer(blocker)
        }
        .disabled(model.launching.contains(draft.itemID))
        .card()
        .confirmationDialog(
            model.translate("Replace your edited prompt?"),
            isPresented: Binding(get: { presetToConfirm != nil }, set: { if !$0 { presetToConfirm = nil } }),
            presenting: presetToConfirm
        ) { preset in
            Button(model.translate("Replace"), role: .destructive) { model.selectPreset(preset, for: draft.itemID) }
            Button(model.translate("Cancel"), role: .cancel) {}
        } message: { _ in
            Text(model.translate("Choosing a preset discards the text you wrote."))
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle().strokeBorder(Palette.textMuted, lineWidth: 1).frame(width: 8, height: 8)
            Text(model.translate("Prepare Session · #{{id}}", ["id": draft.itemID.number]))
                .font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
            Spacer()
            Button(action: openSettings) { Label(model.translate("Templates"), systemImage: "slider.horizontal.3") }
                .buttonStyle(SecondaryButtonStyle(size: .small))
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Palette.surfaceMuted)
    }

    // MARK: - Worktree

    private var reusableWorktrees: [SavedWorktree] {
        model.reusableWorktrees(for: draft.itemID, sourceBranch: isPullRequest ? draft.branch : nil, in: repository)
    }

    private var savedWorktree: SavedWorktree? {
        let saved = reusableWorktrees
        return saved.first { $0.path == draft.reusedWorktreePath } ?? saved.first
    }

    private var isPullRequest: Bool { draft.kind == .pullRequest }

    private func worktreeChoice(_ saved: SavedWorktree) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                SectionLabel(text: model.translate("Saved Worktree Detected"))
                let all = reusableWorktrees
                if all.count > 1, draft.reusedWorktreePath != nil {
                    Picker("", selection: Binding(
                        get: { saved.path },
                        set: { path in model.reuseWorktree(all.first { $0.path == path }, for: draft.itemID, in: repository) }
                    )) {
                        ForEach(all) { Text(verbatim: $0.branch).tag($0.path) }
                    }
                    .labelsHidden().controlSize(.small).fixedSize()
                } else {
                    Text(verbatim: "\(saved.path) (\(saved.branch))")
                        .font(.mono(10)).foregroundStyle(Palette.textMuted).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            // The branch of a pull request can only be checked out once, so its worktree is always reused.
            if !isPullRequest { PillSegment(
                options: [
                    PillOption(true, model.translate("Reuse existing")), PillOption(false, model.translate("New branch")),
                ],
                selection: Binding(
                    get: { draft.reusedWorktreePath != nil },
                    set: { model.reuseWorktree($0 ? saved : nil, for: draft.itemID, in: repository) }
                )
            ) }
        }
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.borderFaint).frame(height: 1) }
    }

    // MARK: - Fields

    private var profileFields: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(text: model.translate("CLI Profile")).frame(height: 16)
            // Next to each other if the permission mode can be read in full, otherwise below each other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    modelField.frame(minWidth: 110)
                    permissionPicker.fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    modelField
                    permissionPicker
                }
            }
        }
    }

    private var modelField: some View {
        TextField(model.translate("Model"), text: Binding(
            get: { draft.profile.model },
            set: { model in change { $0.model = model } }
        ))
        .fieldStyle(mono: true, height: 26)
        .help(model.translate("Model"))
    }

    private var permissionPicker: some View {
        Picker("", selection: Binding(
            get: { draft.profile.permissionMode },
            set: { mode in change { $0.permissionMode = mode } }
        )) {
            ForEach(PermissionMode.allCases) { Text(model.translate($0.label)).tag($0) }
        }
        .labelsHidden()
        .help(model.translate("Permission Mode"))
    }

    private func change(_ edit: (inout CLIProfile) -> Void) {
        var profile = draft.profile
        edit(&profile)
        model.setProfile(profile, for: draft.itemID)
    }

    private func branchField(_ blocker: SessionModel.RunBlocker?) -> some View {
        let fixed = draft.reusedWorktreePath != nil || isPullRequest
        let invalid = blocker != nil && blocker != .emptyPrompt
        return VStack(alignment: .leading, spacing: 4) {
            SectionLabel(text: model.translate(isPullRequest ? "Existing PR Branch" : fixed ? "Existing Branch" : "New Branch")).frame(height: 16)
            TextField("", text: Binding(get: { draft.branch }, set: { model.setBranch($0, for: draft.itemID) }))
                .focused($branchFocused)
                .onChange(of: branchFocused) { _, focused in if !focused { model.finishBranch(for: draft.itemID) } }
                .disabled(fixed)
                .fieldStyle(mono: true, height: 26, invalid: invalid, readOnly: fixed)
        }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(text: model.translate("Prompt Preset"))
            FlowLayout(spacing: 6) {
                ForEach(model.templates(for: draft)) { template in
                    Button(template.label) {
                        if draft.isPromptEdited {
                            presetToConfirm = template.id
                        } else {
                            model.selectPreset(template.id, for: draft.itemID)
                        }
                    }
                    .buttonStyle(ChoiceButtonStyle(active: draft.preset == template.id))
                }
            }
        }
    }

    private var promptEditor: some View {
        VStack(spacing: 6) {
            HStack {
                Text(model.translate("Customize prompt before starting session"))
                Spacer()
                Text(model.translate("{{count}} chars", ["count": draft.prompt.count])).font(.mono(11))
            }
            .font(.ui(11)).foregroundStyle(Palette.textMuted)
            PromptEditor(
                text: Binding(get: { draft.prompt }, set: { model.setPrompt($0, for: draft.itemID) }),
                placeholder: model.translate("Write instructions for the CLI session...")
            )
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxHeight: .infinity)
    }

    private func footer(_ blocker: SessionModel.RunBlocker?) -> some View {
        HStack(spacing: 12) {
            Button(model.translate(model.status(of: draft.itemID) == nil ? "Discard" : "Cancel")) { model.discardDraft(draft.itemID) }
                .buttonStyle(SecondaryButtonStyle())
            Spacer()
            if let problem = blocker.map({ model.message(for: $0, branch: draft.branch) }) ?? model.launchFailures[draft.itemID] {
                Text(problem)
                    .font(.ui(11)).foregroundStyle(Palette.danger).textSelection(.enabled)
                    .lineLimit(3).help(problem)
            }
            Button { Task { await model.run(draft.itemID, in: repository) } } label: {
                HStack(spacing: 6) {
                    if model.launching.contains(draft.itemID) {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "play.fill").font(.ui(10))
                    }
                    Text(model.translate("Run Session"))
                    Text(verbatim: "⌘↵").font(.mono(10)).opacity(0.75)
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(blocker != nil)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Palette.surfaceMuted)
    }
}
