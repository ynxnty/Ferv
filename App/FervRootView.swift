import BoardFeature
import DesignSystem
import Domain
import RepositoryFeature
import SessionFeature
import SettingsFeature
import SwiftUI
import WorkItemFeature

enum ViewMode: Hashable {
    case split
    case board
}

struct FervRootView: View {
    @Environment(SettingsModel.self) private var model
    @Environment(RepositoryModel.self) private var repositories
    @Environment(WorkItemModel.self) private var workItems
    @Environment(WorktreeModel.self) private var worktrees
    @Environment(SessionModel.self) private var sessions
    @Environment(BoardModel.self) private var board
    @Environment(SessionNotifier.self) private var notifier
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewMode = ViewMode.split
    /// Whether the details of the selected item cover the board.
    @State private var boardDetailOpen = false
    @State private var newItem: NewItemModel?
    @State private var palette: PaletteModel?
    @State private var settingsOpen = false
    @State private var pullRequest: PullRequestModel?
    @State private var push: PushModel?
    @State private var closing: ClosingModel?

    let git: any GitPublishing
    let github: any GitHubPullRequests

    var body: some View {
        @Bindable var worktrees = worktrees

        NavigationSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    RepositorySidebarSection()
                    WorkItemSidebarSection()
                    SessionSidebarSection(
                        selected: workItems.detailTab == .session ? workItems.selectedItemID : nil
                    ) { open($0.itemID) }
                }
                .padding(10)
            }
            .scrollIndicators(.never)
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
                .background(Palette.sidebar)
        } detail: {
            // Text editors and scroll views report the height of their whole content, and the split view would grow
            // past the window to fit it. A fixed size makes them scroll instead.
            GeometryReader { geometry in
                Group {
                    if viewMode == .board, let repository = workItems.activeRepository {
                        boardView(repository)
                    } else {
                        WorkItemSplitView()
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .background(Palette.appBackground)
            .environment(\.workItemSlots, slots)
        }
        .overlay {
            if let palette { PaletteView(model: palette, close: { self.palette = nil }, open: open) }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { palette = palette == nil ? workItems.palette(for: repositories.repositories) : nil } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(IconButtonStyle(bordered: true))
                .keyboardShortcut("k")
                .help(model.translate("Search and jump (⌘K)"))
            }
            ToolbarItem(placement: .primaryAction) {
                PillSegment(options: [
                    PillOption(ViewMode.split, model.translate("Split List"), icon: "list.bullet.rectangle"),
                    PillOption(.board, model.translate("Board"), icon: "rectangle.split.3x1"),
                ], selection: $viewMode, fontSize: 12)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { settingsOpen = true } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(IconButtonStyle(bordered: true))
                .help(model.translate("Settings"))
            }
            ToolbarItem(placement: .primaryAction) {
                Button { model.toggleAppearance() } label: {
                    Image(systemName: model.isDark ? "sun.max" : "moon")
                }
                .buttonStyle(IconButtonStyle(bordered: true))
                .help(model.translate("Toggle theme"))
            }
        }
        .sheet(isPresented: $settingsOpen) {
            SettingsSheet()
                .environment(model)
                .preferredColorScheme(model.colorScheme)
        }
        .sheet(item: $pullRequest) { pullRequest in
            PullRequestSheet(model: pullRequest) { id in
                // An existing pull request only got new commits.
                Task {
                    if pullRequest.existing == nil {
                        await workItems.showCreated(id, in: pullRequest.repository)
                    } else {
                        await workItems.refresh(id)
                    }
                }
            }
            .preferredColorScheme(model.colorScheme)
        }
        .sheet(item: $push) { push in
            PushSheet(model: push) {
                Task { await workItems.refresh(push.record.itemID) }
            }
            .preferredColorScheme(model.colorScheme)
        }
        .sheet(item: $newItem) { item in
            NewItemSheet(model: item) { id in
                boardDetailOpen = true
                Task { await workItems.showCreated(id, in: item.repository) }
            }
            .preferredColorScheme(model.colorScheme)
        }
        .sheet(item: $closing) { closing in
            ClosingDialog(model: closing, onClosed: finish)
                .preferredColorScheme(model.colorScheme)
        }
        .sheet(item: $worktrees.pendingRemoval) { pending in
            RemoveWorktreeDialog(pending: pending)
                .environment(worktrees)
                .preferredColorScheme(model.colorScheme)
        }
        .onChange(of: model.settings.language, initial: true) { _, language in
            repositories.language = language
            workItems.language = language
            worktrees.language = language
            board.language = language
        }
        .onChange(of: notifier.clicked, initial: true) { _, item in
            guard let item else { return }
            notifier.clicked = nil
            open(item)
        }
        .onChange(of: workItems.summaries) { _, items in
            // Keeps the count in the sidebar in step with the list.
            if let repository = workItems.activeRepository, workItems.lastSyncedAt != nil {
                repositories.openCounts[repository.id] = items.count { $0.state.isOpen }
            }
            // The list can lag behind GitHub, so a difference is only a reason to ask.
            let states = Dictionary(items.map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first })
            let changed = sessions.liveSessions.filter { session in
                states[session.itemID].map { $0.isOpen != session.itemState.isOpen } ?? false
            }
            Task { await checkItems(of: changed) }
        }
        .onChange(of: worktrees.worktrees) {
            repositories.repositories.forEach(sessions.dropMissingWorktrees)
        }
        .onChange(of: model.settings) { _, settings in
            sessions.settings = settings
        }
        .task {
            await repositories.refreshOpenCounts()
        }
        .task {
            await reconcileWorktrees()
        }
        .task {
            // The regular sync only covers the repository on screen, but Sessions run in all of them.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await checkItems(of: sessions.liveSessions)
            }
        }
        .task(id: repositories.selectedRepositoryID) {
            let repository = repositories.selectedRepository
            workItems.setActiveRepository(repository)
            if repository != nil {
                await workItems.runAutoSync()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let repository = repositories.selectedRepository else { return }
            Task { await workItems.sync(repository: repository, trigger: .appBecameActive) }
            Task { await reconcileWorktrees() }
            Task { await checkItems(of: sessions.liveSessions) }
        }
    }

    /// Ends Sessions whose item was closed outside Ferv, for example by the agent (SESS-16).
    private func checkItems(of live: [LiveSession]) async {
        guard !live.isEmpty else { return }
        sessions.updateItemStates(await workItems.states(of: live.map(\.itemID)))
    }

    /// GitHub has accepted the merge or close. Only now local work is cleaned up.
    private func finish(_ closing: ClosingModel) {
        Task {
            if let repository = repositories.repository(named: closing.item.id.repository) {
                let worktree = closing.removesWorktree ? closing.localWork.worktree : nil
                await sessions.finish(
                    closing.item.id, endingSessionOf: closing.endsSession ? closing.localWork.sessionItem : nil,
                    removing: worktree, in: repository
                )
            }
            await workItems.refresh(closing.item.id)
        }
    }

    private func reconcileWorktrees() async {
        await worktrees.reconcile(with: repositories.repositories)
        repositories.repositories.forEach(sessions.dropMissingWorktrees)
    }

    private func open(_ destination: PaletteDestination) {
        switch destination {
        case .screen(.splitList): viewMode = .split
        case .screen(.board): viewMode = .board
        case .screen(.settings): settingsOpen = true
        case .repository(let repository): repositories.select(repository)
        case .item(let item, let repository):
            repositories.select(repository)
            boardDetailOpen = true
            Task { await workItems.reveal(item.id, in: repository) }
        }
    }

    private func boardView(_ repository: Repository) -> some View {
        @Bindable var workItems = workItems
        return BoardView(
            repository: repository, items: workItems.summaries, kind: $workItems.filter.kind, canCreate: !workItems.isOffline,
            status: slots.status, create: { newItem = workItems.newItem() }
        ) { id in
            boardDetailOpen = true
            Task { await workItems.openItem(id) }
        }
        .overlay(alignment: .trailing) {
            if boardDetailOpen, workItems.selectedItemID != nil {
                ZStack(alignment: .trailing) {
                    Color.black.opacity(0.3).onTapGesture { boardDetailOpen = false }
                    WorkItemDetailPane { boardDetailOpen = false }
                        .id(workItems.selectedItemID)
                        .frame(maxWidth: 900, maxHeight: .infinity)
                        .background(Palette.surface)
                        .overlay(alignment: .leading) { Rectangle().fill(Palette.border).frame(width: 1) }
                        .transition(.move(edge: .trailing))
                }
                .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.92), value: boardDetailOpen)
        .clipped()
    }

    /// Shows an item's Session, switching the repository if necessary.
    private func open(_ id: WorkItemID) {
        guard let repository = repositories.repository(named: id.repository) else { return }
        repositories.select(repository)
        workItems.detailTab = .session
        boardDetailOpen = true
        sessions.showSession(true, for: id)
        Task { await workItems.reveal(id, in: repository) }
    }

    private var slots: WorkItemSlots {
        var slots = WorkItemSlots()
        slots.assignedAgent = { id in
            sessions.records[id].map { record in AnyView(AssignedAgentView(record: record) { open(id) }) }
        }
        slots.status = { AnyView(SessionStatusLabel(item: $0)) }
        slots.metadata = { item in
            guard let repository = repositories.repository(named: item.id.repository) else { return AnyView(EmptyView()) }
            return AnyView(VStack(alignment: .leading, spacing: 0) {
                StageSection(item: item.summary)
                WorkspaceSection(item: item.id, repository: repository)
            })
        }
        slots.actions = { item in
            guard let repository = repositories.repository(named: item.id.repository) else { return AnyView(EmptyView()) }
            return AnyView(HStack(spacing: 8) {
                if item.state.isOpen, let record = sessions.records[item.id] {
                    PublishButton(record: record, isOffline: workItems.isOffline) { record in
                        if record.kind == .issue {
                            pullRequest = PullRequestModel(
                                record: record, issueTitle: item.title, repository: repository,
                                language: model.settings.language, git: git, github: github
                            )
                        } else {
                            push = PushModel(record: record, branch: item.sourceBranch ?? record.worktree.branch, repository: repository, language: model.settings.language, git: git)
                        }
                    }
                }
                AssignButton(item: item, repository: repository) {
                    settingsOpen = true
                } onAssign: {
                    workItems.detailTab = .session
                }
            })
        }
        slots.close = { item, action in
            guard let repository = repositories.repository(named: item.id.repository) else { return }
            closing = workItems.closing(item, by: action, localWork: sessions.localWork(for: item, in: repository))
        }
        slots.session = { item in
            guard let repository = repositories.repository(named: item.id.repository) else { return nil }
            return AnyView(SessionTab(item: item, repository: repository) { settingsOpen = true })
        }
        return slots
    }
}
