import DesignSystem
import RepositoryFeature
import SettingsFeature
import SwiftUI
import WorkItemFeature

struct FervRootView: View {
    @Environment(SettingsModel.self) private var model
    @Environment(RepositoryModel.self) private var repositories
    @Environment(WorkItemModel.self) private var workItems
    @Environment(\.scenePhase) private var scenePhase
    @State private var settingsOpen = false

    var body: some View {
        NavigationSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    RepositorySidebarSection()
                    WorkItemSidebarSection()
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
        .onChange(of: model.settings.language, initial: true) { _, language in
            repositories.language = language
            workItems.language = language
        }
        .task {
            await repositories.refreshOpenCounts()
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
        }
    }
}
