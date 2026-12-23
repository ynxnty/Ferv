import SwiftUI

struct DetailPane: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem
    var onClose: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(item: item, onClose: onClose)
            Divider()
            ZStack {
                switch store.detailTab {
                case .session:
                    SessionPane(item: item)
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Palette.surfaceMuted.opacity(0.5))
                        .transition(.opacity)
                case .overview:
                    OverviewTab(item: item).transition(.opacity)
                case .commits:
                    ScrollView { CommitsTab(item: item).padding(24) }.transition(.opacity)
                case .files:
                    ScrollView { FilesTab(item: item).padding(24) }.transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.18), value: store.detailTab)
        }
        .background(Palette.surface)
        .onAppear(perform: normalizeTab)
        .onChange(of: item.id) { normalizeTab() }
    }

    private func normalizeTab() {
        if item.type == .issue && (store.detailTab == .commits || store.detailTab == .files) {
            store.detailTab = .overview
        }
    }
}

// MARK: - Header

struct DetailHeader: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem
    var onClose: (() -> Void)?
    @Namespace private var tabNS

    var body: some View {
        let repo = store.repo(item.repoId)
        let session = store.sessions[item.id]

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(repo.name).fontWeight(.medium).foregroundStyle(Palette.textSecondary)
                Text("/")
                Text(item.type == .pr ? store.t("Pull Requests") : store.t("Issues"))
                Text("/")
                Text("#\(item.id)").font(.mono(12)).foregroundStyle(Palette.textStrong)
                Spacer()
                if let onClose {
                    Button(action: onClose) { Image(systemName: "xmark") }
                        .buttonStyle(IconButtonStyle())
                        .keyboardShortcut(.cancelAction)
                }
            }
            .font(.ui(12))
            .foregroundStyle(Palette.textMuted)
            .frame(minHeight: 24)
            .padding(.bottom, 6)

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text(item.title).font(.ui(18, .semibold)).foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Badge(text: stateLabel, variant: item.state == .open ? .solid : .secondary)
                            .id("\(item.id)-\(item.state)-\(item.stage)")
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                    HStack(spacing: 8) {
                        Text(item.author).fontWeight(.medium).foregroundStyle(Palette.textStrong)
                        Text(store.t("opened {{time}}", ["time": item.createdAt]))
                        if item.type == .pr, let src = item.sourceBranch {
                            Text("·")
                            BranchFlow(source: src, target: item.targetBranch ?? "main", size: 11)
                                .foregroundStyle(Palette.textSecondary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Palette.subtle))
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border))
                        }
                    }
                    .font(.ui(12)).foregroundStyle(Palette.textMuted)
                }
                Spacer(minLength: 12)
                actions(session: session)
            }

            tabs(session: session).padding(.top, 16)
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: item.state)
    }

    private var stateLabel: String {
        switch item.state {
        case .open: return store.t(item.stage.title)
        case .merged: return store.t("Merged")
        case .closed: return store.t("Closed")
        }
    }

    @ViewBuilder
    private func actions(session: AgentSession?) -> some View {
        HStack(spacing: 8) {
            if item.state == .open {
                // Native split button: primary click opens the draft, the arrow picks a CLI profile.
                Menu {
                    Section(store.t("Prepare Prompt With")) {
                        ForEach(store.profiles.filter(\.enabled)) { prof in
                            Button {
                                store.openDraft(item.id, profileId: prof.id)
                            } label: {
                                Text(prof.name)
                                Text("\(prof.binary) · \(prof.model)")
                            }
                        }
                    }
                    Divider()
                    Button { store.settingsOpen = true } label: {
                        Label(store.t("Configure Profiles & Templates..."), systemImage: "slider.horizontal.3")
                    }
                } label: {
                    if let session, session.status != .draft {
                        Text(store.t("Re-assign"))
                    } else {
                        Text(store.t("Assign"))
                    }
                } primaryAction: {
                    withAnimation(.easeOut(duration: 0.2)) { store.openDraft(item.id) }
                }
                .menuStyle(.button)
                .controlSize(.large)
                .fixedSize()
                .help(store.t("Choose CLI profile"))
            }

            if item.type == .pr && item.state == .open {
                Menu {
                    Button {
                        store.updateStage(item.id, .ready)
                        store.addComment(item.id, store.t("Approved these changes."))
                    } label: { Label(store.t("Approve PR"), systemImage: "checkmark.circle") }
                    Button {
                        store.updateStage(item.id, .changesRequested)
                        store.addComment(item.id, store.t("Requested changes on this PR."))
                    } label: { Label(store.t("Request changes"), systemImage: "exclamationmark.circle") }
                } label: {
                    Text(store.t("Approve"))
                }
                .menuStyle(.button)
                .controlSize(.large)
                .fixedSize()
            }

            if item.state == .open {
                Button {
                    store.updateState(item.id, item.type == .pr ? .merged : .closed)
                } label: {
                    if item.type == .pr {
                        Label(store.t("Merge"), systemImage: "arrow.triangle.merge")
                    } else {
                        Label(store.t("Close issue"), systemImage: "checkmark")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(iconAnimation: .bounce))
            } else if item.state == .closed {
                Button(store.t("Reopen")) { store.updateState(item.id, .open) }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func tabs(session: AgentSession?) -> some View {
        HStack(spacing: 20) {
            tabButton(.overview, title: store.t("Overview"), icon: nil, count: item.comments.count)
            tabButton(.session, title: store.t("Session"), icon: "terminal", count: nil, status: session?.status)
            if item.type == .pr {
                tabButton(.commits, title: store.t("Commits"), icon: "smallcircle.filled.circle", count: item.commits.count)
                tabButton(.files, title: store.t("Files Changed"), icon: "plusminus", count: item.files.count)
            }
            Spacer()
        }
    }

    private func tabButton(_ tab: DetailTab, title: String, icon: String?, count: Int?, status: SessionStatus? = nil) -> some View {
        @Bindable var store = store
        let active = store.detailTab == tab
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { store.detailTab = tab }
        } label: {
            VStack(spacing: 8) {
                HStack(spacing: 5) {
                    if let icon { Image(systemName: icon).font(.ui(11)) }
                    Text(title)
                    if let count { CountPill(count: count) }
                    if let status { SessionStatusDot(status: status) }
                }
                .font(.ui(12, .medium))
                .foregroundStyle(active ? Palette.text : Palette.textMuted)
                ZStack {
                    Rectangle().fill(.clear).frame(height: 2)
                    if active {
                        Rectangle().fill(Palette.text).frame(height: 2).matchedGeometryEffect(id: "tab", in: tabNS)
                    }
                }
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Overview

struct OverviewTab: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    descriptionCard
                    if item.type == .pr && item.ciStatus != .none { ciCard }
                    if !item.comments.isEmpty { activity }
                    CommentComposer(itemId: item.id)
                }
                .padding(24)
            }
            .scrollIndicators(.never)
            Divider()
            ScrollView {
                MetadataSidebar(item: item).padding(20)
            }
            .scrollIndicators(.never)
            .frame(width: 270)
            .background(Palette.surfaceMuted.opacity(0.5))
        }
    }

    private var descriptionCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Avatar(initials: item.authorInitials)
                Text(item.author).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                Text(store.t("commented {{time}}", ["time": item.createdAt])).font(.ui(12)).foregroundStyle(Palette.textMuted)
                Spacer()
                Badge(text: store.t("Author"))
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Palette.surfaceMuted)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                Text(item.description).font(.ui(13)).foregroundStyle(Palette.textSecondary).lineSpacing(3)
                    .textSelection(.enabled)
                if let checklist = item.checklist, !checklist.isEmpty {
                    Divider().opacity(0.6)
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: store.t("Checklist"), size: 11)
                        ForEach(Array(checklist.enumerated()), id: \.offset) { idx, chk in
                            Toggle(isOn: Binding(get: { chk.done }, set: { _ in
                                withAnimation(.easeOut(duration: 0.15)) { store.toggleChecklist(item.id, idx) }
                            })) {
                                Text(chk.text).font(.ui(12))
                                    .strikethrough(chk.done)
                                    .foregroundStyle(chk.done ? Palette.textFaint : Palette.textSecondary)
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
            }
            .padding(16)
        }
        .card()
    }

    private var ciCard: some View {
        HStack(spacing: 10) {
            CIIcon(status: item.ciStatus)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.t("CI Pipeline — {{summary}}", ["summary": item.ciSummary ?? ""]))
                    .font(.ui(12, .medium)).foregroundStyle(Palette.textStrong)
                Text(store.t("Build, Typecheck, ael check, and Unit Tests")).font(.ui(11)).foregroundStyle(Palette.textMuted)
            }
            Spacer()
            Badge(text: "GitHub Actions")
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .card(fill: Palette.surfaceMuted)
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel(text: store.t("Activity"), size: 11)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(item.comments) { comment in
                    HStack(alignment: .top, spacing: 12) {
                        Avatar(initials: comment.initials).padding(.top, 6)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(comment.author).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                                if let role = comment.role { Badge(text: store.t(role), variant: .secondary) }
                                Text(comment.createdAt).font(.ui(12)).foregroundStyle(Palette.textFaint)
                            }
                            Text(comment.body).font(.ui(12)).foregroundStyle(Palette.textSecondary).lineSpacing(2)
                                .textSelection(.enabled)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .background(alignment: .leading) {
                Rectangle().fill(Palette.border).frame(width: 1).padding(.leading, 10).padding(.vertical, 8)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: item.comments.count)
    }
}

struct CommentComposer: View {
    @Environment(AppStore.self) private var store
    let itemId: Int
    @State private var tab = "write"
    @State private var text = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                PillSegment(options: [PillOption("write", store.t("Write")), PillOption("preview", store.t("Preview"))],
                            selection: $tab)
                Spacer()
            }
            .padding(8)
            .background(Palette.surfaceMuted)
            Divider()

            Group {
                if tab == "write" {
                    PromptEditor(text: $text, placeholder: store.t("Leave a comment..."), minHeight: 84, fill: .clear, mono: false)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.surface, lineWidth: 2))
                } else {
                    Group {
                        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(store.t("Nothing to preview")).italic().foregroundStyle(Palette.textFaint)
                        } else {
                            Text(LocalizedStringKey(text)).foregroundStyle(Palette.textSecondary)
                        }
                    }
                    .font(.ui(12))
                    .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                    .padding(14)
                }
            }

            Divider()
            HStack {
                Text(store.t("Markdown supported")).font(.ui(11)).foregroundStyle(Palette.textFaint)
                Spacer()
                Button {
                    let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !body.isEmpty else { return }
                    store.addComment(itemId, body)
                    text = ""
                    tab = "write"
                } label: { Label(store.t("Comment"), systemImage: "paperplane") }
                    .buttonStyle(PrimaryButtonStyle(size: .small))
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Palette.surfaceMuted)
        }
        .card()
    }
}

// MARK: - Metadata sidebar

struct MetadataSidebar: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem

    var body: some View {
        let session = store.sessions[item.id]
        let assigned: AgentProfile? = session.flatMap { $0.status != .draft ? store.profile($0.profileId) : nil }
        let saved = store.savedWorktrees[item.id]

        VStack(alignment: .leading, spacing: 0) {
            block(first: true) {
                SectionLabel(text: store.t("Board Stage"), icon: "square.3.layers.3d", size: 11)
                Picker("", selection: Binding(get: { item.stage }, set: { store.updateStage(item.id, $0) })) {
                    ForEach(KanbanStage.allCases) { Text(store.t($0.title)).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            block {
                SectionLabel(text: store.t("Assignees"), size: 11)
                if let assigned, let session {
                    Button { store.detailTab = .session } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label(assigned.name, systemImage: "terminal").font(.ui(12, .medium)).foregroundStyle(Palette.textStrong)
                                Spacer()
                                SessionStatusDot(status: session.status)
                            }
                            HStack {
                                Text(assigned.model)
                                Spacer()
                                Text(store.t("Session →"))
                            }
                            .font(.mono(10)).foregroundStyle(Palette.textMuted)
                        }
                        .padding(8)
                        .card(radius: 6, fill: Palette.surfaceRaised)
                    }
                    .buttonStyle(.plain)
                }
                if item.assignees.isEmpty && assigned == nil {
                    Text(store.t("Unassigned")).font(.ui(12)).foregroundStyle(Palette.textFaint)
                } else {
                    ForEach(item.assignees, id: \.self) { person in
                        HStack(spacing: 8) {
                            Avatar(initials: person.initials)
                            Text(person.name).font(.ui(12)).foregroundStyle(Palette.textStrong)
                        }
                    }
                }
            }

            if let session, let assigned {
                block {
                    SectionLabel(text: store.t("Workspace"), icon: "cpu", size: 11)
                    worktreeCard(path: session.worktreePath, branch: session.branch,
                                 profile: "\(assigned.name) · \(assigned.model)") { store.removeWorktree(item.id) }
                }
            } else if let saved {
                block {
                    HStack {
                        SectionLabel(text: store.t("Workspace"), icon: "cpu", size: 11)
                        Spacer()
                        Badge(text: store.t("Saved"), size: 10)
                    }
                    worktreeCard(path: saved.path, branch: saved.branch, profile: nil) { store.removeSavedWorktree(item.id) }
                }
            }

            if item.type == .pr {
                block {
                    SectionLabel(text: store.t("Reviewers"), icon: "person.2", size: 11)
                    if item.reviewers.isEmpty {
                        Text(store.t("No reviewers")).font(.ui(12)).foregroundStyle(Palette.textFaint)
                    }
                    ForEach(item.reviewers, id: \.self) { reviewer in
                        HStack {
                            Avatar(initials: reviewer.initials)
                            Text(reviewer.name).font(.ui(12)).foregroundStyle(Palette.textStrong)
                            Spacer()
                            switch reviewer.status {
                            case .approved: Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success)
                            case .changesRequested: Image(systemName: "exclamationmark.circle").foregroundStyle(Palette.warning)
                            case .pending: Image(systemName: "clock").foregroundStyle(Palette.textFaint)
                            }
                        }
                        .font(.ui(12))
                    }
                }
            }

            block {
                SectionLabel(text: store.t("Labels"), icon: "tag", size: 11)
                FlowLayout(spacing: 6) { ForEach(item.labels, id: \.self) { Badge(text: $0) } }
            }

            block {
                SectionLabel(text: store.t("Milestone"), icon: "flag", size: 11)
                Text(item.milestone ?? store.t("None")).font(.ui(12, .medium)).foregroundStyle(Palette.textStrong)
            }

            if let linked = item.linkedIssues, !linked.isEmpty {
                block {
                    SectionLabel(text: store.t("Linked Issues"), icon: "link", size: 11)
                    FlowLayout(spacing: 6) { ForEach(linked, id: \.self) { Badge(text: $0, variant: .secondary, mono: true) } }
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: session?.status)
    }

    private func block<Content: View>(first: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, first ? 0 : 12)
            .padding(.bottom, 16)
            .overlay(alignment: .top) { if !first { Rectangle().fill(Palette.border).frame(height: 1) } }
    }

    private func worktreeCard(path: String, branch: String, profile: String?, onRemove: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(path).font(.mono(11)).foregroundStyle(Palette.textStrong).textSelection(.enabled)
            Label(branch, systemImage: "arrow.triangle.branch").font(.mono(10)).foregroundStyle(Palette.textMuted).lineLimit(1)
            if let profile { Text(profile).font(.mono(10)).foregroundStyle(Palette.textFaint) }
            Button(action: onRemove) { Label(store.t("Remove worktree"), systemImage: "trash").font(.ui(11)) }
                .buttonStyle(DangerLinkStyle())
                .padding(.top, 2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 6, fill: Palette.surfaceRaised)
    }
}

struct DangerLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, _ in
            configuration.label.foregroundStyle(hovering ? Palette.danger : Palette.textMuted)
        }
    }
}

// MARK: - Commits / Files

struct CommitsTab: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem
    var body: some View {
        VStack(spacing: 8) {
            if item.commits.isEmpty {
                Text(store.t("No commits recorded.")).font(.ui(12)).foregroundStyle(Palette.textMuted).padding(.vertical, 32)
            }
            ForEach(Array(item.commits.enumerated()), id: \.element.sha) { index, commit in
                HStack(spacing: 12) {
                    Image(systemName: "smallcircle.filled.circle").foregroundStyle(Palette.textFaint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(commit.message).font(.ui(12, .medium)).foregroundStyle(Palette.textStrong).lineLimit(1)
                        Text(store.t("{{author}} committed {{time}}", ["author": commit.author, "time": commit.time]))
                            .font(.ui(11)).foregroundStyle(Palette.textMuted)
                    }
                    Spacer()
                    Text(commit.sha).font(.mono(11)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.subtle))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border))
                        .textSelection(.enabled)
                }
                .padding(12)
                .card()
                .riseIn(delay: Double(index) * 0.03)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct FilesTab: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem
    var body: some View {
        VStack(spacing: 16) {
            if item.files.isEmpty {
                Text(store.t("No file diffs available for preview.")).font(.ui(12)).foregroundStyle(Palette.textMuted).padding(.vertical, 32)
            }
            ForEach(item.files, id: \.path) { file in
                VStack(spacing: 0) {
                    HStack {
                        Text(file.path).font(.mono(12)).foregroundStyle(Palette.textStrong)
                        Spacer()
                        Text("+\(file.additions)").foregroundStyle(Palette.success)
                        Text("-\(file.deletions)").foregroundStyle(Palette.danger)
                    }
                    .font(.mono(11))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Palette.surfaceMuted)
                    Divider()
                    ScrollView(.horizontal) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(file.lines.enumerated()), id: \.offset) { _, line in
                                diffRow(line)
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
                .card()
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func diffRow(_ line: DiffLine) -> some View {
        HStack(spacing: 0) {
            Text(line.oldNum.map(String.init) ?? "").frame(width: 32, alignment: .trailing).padding(.trailing, 8).foregroundStyle(Palette.textFaint)
            Text(line.newNum.map(String.init) ?? "").frame(width: 32, alignment: .trailing).padding(.trailing, 8).foregroundStyle(Palette.textFaint)
            Text(line.type == .add ? "+" : line.type == .del ? "-" : " ").frame(width: 16, alignment: .leading)
            Text(line.content).fixedSize().textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.mono(11))
        .foregroundStyle(line.type == .add ? Palette.diffAddText : line.type == .del ? Palette.diffDelText : Palette.textMuted)
        .padding(.horizontal, 12).padding(.vertical, 2)
        .frame(minWidth: 600, maxWidth: .infinity, alignment: .leading)
        .background(line.type == .add ? Palette.diffAddBg : line.type == .del ? Palette.diffDelBg : .clear)
    }
}
