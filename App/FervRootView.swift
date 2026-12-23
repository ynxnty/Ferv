import DesignSystem
import Domain
import RepositoryFeature
import SessionFeature
import SettingsFeature
import SwiftUI
import WorkItemFeature

struct FervRootView: View {
    @Environment(SettingsModel.self) private var model
    @Environment(RepositoryModel.self) private var repositories
    @Environment(WorkItemModel.self) private var workItems
    @Environment(WorktreeModel.self) private var worktrees
    @Environment(SessionModel.self) private var sessions
    @Environment(\.scenePhase) private var scenePhase
    @State private var settingsOpen = false
    @State private var pullRequest: PullRequestModel?
    @State private var push: PushModel?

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
            ZStack {
                Palette.appBackground.ignoresSafeArea()
                WorkItemSplitView()
            }
            .environment(\.workItemSlots, slots)
        }
        .toolbar {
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
                Task { await workItems.showChanged(id, in: pullRequest.repository) }
            }
            .preferredColorScheme(model.colorScheme)
        }
        .sheet(item: $push) { push in
            PushSheet(model: push) {
                Task { await workItems.showChanged(push.record.itemID, in: push.repository) }
            }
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
        }
    }

    private func reconcileWorktrees() async {
        await worktrees.reconcile(with: repositories.repositories)
        repositories.repositories.forEach(sessions.dropMissingWorktrees)
    }

    /// Shows an item's Session, switching the repository if necessary.
    private func open(_ id: WorkItemID) {
        guard let repository = repositories.repository(named: id.repository) else { return }
        repositories.select(repository)
        workItems.detailTab = .session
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
            return AnyView(WorkspaceSection(item: item.id, repository: repository))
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
                            push = PushModel(record: record, repository: repository, language: model.settings.language, git: git)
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
        slots.session = { item in
            guard let repository = repositories.repository(named: item.id.repository) else { return nil }
            return AnyView(SessionTab(item: item, repository: repository) { settingsOpen = true })
        }
        return slots
    }
}
