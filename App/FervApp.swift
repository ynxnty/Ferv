import AgentClient
import BoardFeature
import DesignSystem
import GitClient
import GitHubClient
import Persistence
import RepositoryFeature
import SessionFeature
import SettingsFeature
import SwiftUI
import WorkItemFeature

@main
struct FervApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    private let git = GitClient()
    private let github = GitHubClient()
    @State private var settings: SettingsModel
    @State private var repositories: RepositoryModel
    @State private var workItems: WorkItemModel
    @State private var worktrees: WorktreeModel
    @State private var sessions: SessionModel
    @State private var board: BoardModel
    @State private var notifier: SessionNotifier

    init() {
        let agent = AgentClient()
        let settings = SettingsModel(
            repository: UserDefaultsSettingsRepository(),
            agentClient: agent,
            github: github
        )
        let worktrees = WorktreeModel(git: git, store: UserDefaultsWorktreeStore())
        _settings = State(initialValue: settings)
        _repositories = State(initialValue: RepositoryModel(
            store: UserDefaultsRepositoryStore(),
            git: git,
            github: github
        ))
        _workItems = State(initialValue: WorkItemModel(
            github: github,
            cache: FileWorkItemCache(),
            mergeMethods: UserDefaultsMergeMethodStore()
        ))
        _worktrees = State(initialValue: worktrees)
        let sessions = SessionModel(
            settings: settings.settings,
            worktrees: worktrees,
            git: git,
            agent: agent,
            draftStore: UserDefaultsSessionDraftStore(),
            recordStore: UserDefaultsSessionRecordStore()
        )
        _sessions = State(initialValue: sessions)
        _board = State(initialValue: BoardModel(store: UserDefaultsStageStore()))
        let notifier = SessionNotifier()
        _notifier = State(initialValue: notifier)
        sessions.notifier = notifier
        appDelegate.sessions = sessions
    }

    var body: some Scene {
        // One window: a terminal can only be shown in one place at a time.
        Window("Ferv", id: "main") {
            FervRootView(git: git, github: github)
                .background(QuitOnClose())
                .environment(settings)
                .environment(repositories)
                .environment(workItems)
                .environment(worktrees)
                .environment(sessions)
                .environment(board)
                .environment(notifier)
                .preferredColorScheme(settings.colorScheme)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
    }
}
