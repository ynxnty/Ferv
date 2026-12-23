import SwiftUI

// MARK: - Confirm close / merge

struct ConfirmCloseDialog: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let pending: PendingClose
    @State private var removeWorktree = false

    var body: some View {
        if let item = store.item(pending.itemId) {
            content(item)
        }
    }

    private func content(_ item: WorkItem) -> some View {
        let session = store.sessions[item.id]
        let saved = store.savedWorktrees[item.id]
        let profile = session.map { store.profile($0.profileId) }
        let isMerge = pending.nextState == .merged
        let isPR = item.type == .pr
        let isDraft = session?.status == .draft
        let isBusy = session?.status == .running || session?.status == .waiting
        let isIdle = session?.status == .idle
        let hasSessionWorktree = session != nil && !isDraft
        let hasAnyWorktree = hasSessionWorktree || saved != nil
        let label = isPR ? "PR #\(item.id)" : "Issue #\(item.id)"
        let t = store.t

        let title: String = {
            let v: [String: CustomStringConvertible] = ["item": label]
            if isBusy { return isMerge ? t("Merge {{item}} with active session?", v) : t("Close {{item}} with active session?", v) }
            if isDraft { return isMerge ? t("Merge {{item}} and discard draft?", v) : t("Close {{item}} and discard draft?", v) }
            if isIdle { return isMerge ? t("Merge {{item}} and end session?", v) : t("Close {{item}} and end session?", v) }
            return isMerge ? t("Merge {{item}}?", v) : t("Close {{item}}?", v)
        }()

        let action = isMerge ? t("merge this pull request (cannot be reopened).", [:])
            : isPR ? t("close this pull request without merging.", [:]) : t("close this issue.", [:])

        let description: String = {
            if isBusy {
                let lead = session?.status == .waiting ? t("A session is waiting for confirmation.", [:]) : t("A session is currently running.", [:])
                return "\(lead) \(t("Proceeding will terminate and detach it, then", [:])) \(action)"
            }
            if isDraft {
                return "\(t("This item has an unsent prompt draft. Proceeding will discard it and", [:])) \(action)"
                    + (saved != nil ? " \(t("A saved worktree remains on disk.", [:]))" : "")
            }
            if isIdle { return "\(t("Proceeding will detach the completed session and", [:])) \(action)" }
            if saved != nil {
                let lead = isMerge ? t("This pull request will be merged and cannot be reopened.", [:])
                    : t("This item will be marked as closed. You can reopen it later.", [:])
                return "\(lead) \(t("A saved worktree still exists on disk.", [:]))"
            }
            return isMerge ? t("This pull request will be merged and cannot be reopened.", [:])
                : t("This issue will be marked as closed. You can reopen it later.", [:])
        }()

        let confirmLabel: String = {
            if isBusy { return isMerge ? t("Merge & Terminate", [:]) : t("Close & Terminate", [:]) }
            if isDraft { return isMerge ? t("Merge & Discard", [:]) : t("Close & Discard", [:]) }
            if isIdle { return isMerge ? t("Merge & End Session", [:]) : t("Close & End Session", [:]) }
            return isMerge ? t("Merge Pull Request", [:]) : t("Close Issue", [:])
        }()

        let tone: (bg: Color, border: Color, fg: Color, icon: String) =
            isBusy ? (Palette.dangerBg, Palette.dangerBorder, Palette.danger, "exclamationmark.triangle")
            : (isDraft || isIdle) ? (Palette.warningBg, Palette.warningBorder, Palette.warning, "exclamationmark.circle")
            : (Palette.subtle, Palette.border, Palette.textSecondary, isMerge ? "arrow.triangle.merge" : "checkmark")

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: tone.icon).font(.ui(13)).foregroundStyle(tone.fg)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(tone.bg))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tone.border))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                    Text(description).font(.ui(12)).foregroundStyle(Palette.textMuted).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if isMerge, let src = item.sourceBranch {
                HStack {
                    BranchFlow(source: src, target: item.targetBranch ?? "main", size: 11).foregroundStyle(Palette.textSecondary)
                    Spacer()
                    CIIcon(status: item.ciStatus, showLabel: true, summary: item.ciSummary)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .card(fill: Palette.surfaceMuted)
            }

            if let session, let profile {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("\(profile.name) · \(profile.model)", systemImage: "terminal").font(.ui(12, .medium)).foregroundStyle(Palette.textStrong)
                        Spacer()
                        HStack(spacing: 6) {
                            SessionStatusDot(status: session.status)
                            Text(t(SessionStatusDot.statusText(session.status), [:]))
                        }
                        .font(.ui(11)).foregroundStyle(Palette.textSecondary)
                    }
                    if hasSessionWorktree {
                        Divider()
                        Text(session.worktreePath).lineLimit(1).truncationMode(.middle)
                        Label(session.branch, systemImage: "arrow.triangle.branch").font(.mono(10))
                    }
                }
                .font(.mono(11)).foregroundStyle(Palette.textMuted)
                .padding(12)
                .card(fill: Palette.surfaceMuted)
            }

            if !hasSessionWorktree, let saved {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: t("Saved Worktree", [:]))
                    Text(saved.path).foregroundStyle(Palette.textSecondary).lineLimit(1).truncationMode(.middle)
                    Label(saved.branch, systemImage: "arrow.triangle.branch").font(.mono(10))
                }
                .font(.mono(11)).foregroundStyle(Palette.textMuted)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(fill: Palette.surfaceMuted)
            }

            if hasAnyWorktree {
                Toggle(t("Also remove worktree", [:]), isOn: $removeWorktree).toggleStyle(.checkbox).font(.ui(12))
            }

            HStack {
                Spacer()
                Button(t("Cancel", [:])) { store.pendingClose = nil }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button {
                    withAnimation { store.confirmClose(removeWorktree: removeWorktree) }
                } label: {
                    Label(confirmLabel, systemImage: isMerge ? "arrow.triangle.merge" : "checkmark")
                }
                .buttonStyle(PrimaryButtonStyle(destructive: isBusy, iconAnimation: .bounce))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Palette.surface)
    }
}

// MARK: - Register repository

struct RegisterRepoSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var slug = ""
    @State private var localPath = "~/dev/"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "folder.badge.plus").font(.ui(13)).foregroundStyle(Palette.textStrong)
                    .frame(width: 32, height: 32).card(fill: Palette.subtle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t("Register Repository")).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                    Text(store.t("Connect a repository and its local path for worktrees.")).font(.ui(12)).foregroundStyle(Palette.textMuted)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle())
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(store.t("Repository URL or slug")).font(.ui(12, .medium)).foregroundStyle(Palette.textSecondary)
                TextField("acme-corp/mobile-app", text: $slug).fieldStyle(height: 34)
            }
            VStack(alignment: .leading, spacing: 6) {
                Label(store.t("Local Path"), systemImage: "folder").font(.ui(12, .medium)).foregroundStyle(Palette.textSecondary)
                HStack(spacing: 8) {
                    TextField("~/dev/mobile-app", text: $localPath).fieldStyle(mono: true, height: 34)
                    Button(store.t("Choose…")) { chooseFolder() }.buttonStyle(SecondaryButtonStyle())
                }
            }

            HStack {
                Spacer()
                Button(store.t("Cancel")) { dismiss() }.buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button(store.t("Register")) {
                    store.registerRepo(input: slug, localPath: localPath)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(slug.trimmingCharacters(in: .whitespaces).isEmpty || localPath.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 460)
        .background(Palette.surface)
    }

    /// Native folder picker (an AppKit-only improvement over the web mock).
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            localPath = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }
}

// MARK: - New PR / Issue

struct NewItemSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var repoId = ""
    @State private var title = ""
    @State private var desc = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(store.t("Create New {{type}}", ["type": store.activeWorkType == .issue ? store.t("Issue") : store.t("Pull Request")]))
                    .font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle())
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(store.t("Repository")).font(.ui(12, .medium)).foregroundStyle(Palette.textSecondary)
                Picker("", selection: $repoId) {
                    ForEach(store.repos) { Text($0.fullName).tag($0.id) }
                }
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(store.t("Title")).font(.ui(12, .medium)).foregroundStyle(Palette.textSecondary)
                TextField(store.t("e.g., feat: add OAuth2 PKCE flow"), text: $title).fieldStyle(height: 34)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(store.t("Description")).font(.ui(12, .medium)).foregroundStyle(Palette.textSecondary)
                PromptEditor(text: $desc, placeholder: store.t("Describe the changes or problem..."), minHeight: 80, fill: Palette.surfaceRaised, mono: false)
            }
            HStack {
                Spacer()
                Button(store.t("Cancel")) { dismiss() }.buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button(store.t("Create")) {
                    store.createItem(repoId: repoId, title: title.trimmingCharacters(in: .whitespaces), description: desc)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(Palette.surface)
        .onAppear { repoId = store.activeRepo }
    }
}

// MARK: - Command palette (⌘K)

struct CommandPalette: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @FocusState private var focused: Bool
    @State private var appeared = false

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let items = store.items.filter { q.isEmpty || $0.title.lowercased().contains(q) || "#\($0.id)".contains(q) || $0.repoId.lowercased().contains(q) }.prefix(6)
        let repos = store.repos.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.fullName.lowercased().contains(q) }

        ZStack(alignment: .top) {
            Color.black.opacity(store.darkMode ? 0.6 : 0.3)
                .ignoresSafeArea()
                .onTapGesture(perform: close)

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "command").foregroundStyle(Palette.textFaint)
                    TextField(store.t("Jump to Pull Request, Issue, Repository, or View..."), text: $query)
                        .textFieldStyle(.plain).font(.ui(13)).focused($focused)
                    Button("ESC", action: close)
                        .font(.mono(10)).foregroundStyle(Palette.textMuted)
                        .buttonStyle(.plain)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .card(radius: 4, fill: Palette.surfaceMuted)
                        .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        group(store.t("Views")) {
                            HStack(spacing: 4) {
                                row(icon: "list.bullet.rectangle", title: store.t("Split List")) { store.viewMode = .split }
                                row(icon: "rectangle.split.3x1", title: store.t("Board")) { store.viewMode = .board }
                            }
                        }
                        if !repos.isEmpty {
                            group(store.t("Repositories")) {
                                ForEach(repos) { repo in
                                    row(icon: "folder", title: repo.fullName, trailing: repo.localPath) { store.activeRepo = repo.id }
                                }
                            }
                        }
                        if !items.isEmpty {
                            group(store.t("Pull Requests & Issues")) {
                                ForEach(Array(items)) { item in
                                    Button {
                                        store.reveal(itemId: item.id)
                                        close()
                                    } label: {
                                        HStack(spacing: 8) {
                                            ItemTypeIcon(type: item.type, state: item.state, size: 12)
                                            Text("#\(item.id)").font(.mono(12)).foregroundStyle(Palette.textFaint)
                                            Text(item.title).lineLimit(1).foregroundStyle(Palette.textStrong)
                                            Spacer()
                                            Badge(text: item.repoId)
                                        }
                                        .font(.ui(12))
                                        .padding(.horizontal, 10).padding(.vertical, 8)
                                    }
                                    .buttonStyle(RowButtonStyle())
                                }
                            }
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 320)
            }
            .frame(width: 540)
            .background(
                RoundedRectangle(cornerRadius: 12).fill(Palette.surface)
                    .shadow(color: .black.opacity(0.25), radius: 30, y: 10)
            )
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.border))
            .padding(.top, 80)
            .scaleEffect(appeared ? 1 : 0.97, anchor: .top)
            .offset(y: appeared ? 0 : -8)
        }
        .onAppear {
            focused = true
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { appeared = true }
        }
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.15)) { store.cmdOpen = false }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionLabel(text: title).padding(.horizontal, 8).padding(.vertical, 4)
            content()
        }
    }

    private func row(icon: String, title: String, trailing: String? = nil, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation { action() }
            close()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.ui(11)).foregroundStyle(Palette.textMuted)
                Text(title).foregroundStyle(Palette.textStrong)
                Spacer()
                if let trailing { Text(trailing).font(.mono(10)).foregroundStyle(Palette.textFaint) }
            }
            .font(.ui(12))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(RowButtonStyle())
    }
}
