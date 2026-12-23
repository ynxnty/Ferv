import DesignSystem
import RepositoryFeature
import SettingsFeature
import SwiftUI

struct FervRootView: View {
    @Environment(SettingsModel.self) private var model
    @Environment(RepositoryModel.self) private var repositories
    @State private var settingsOpen = false

    var body: some View {
        NavigationSplitView {
            RepositorySidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
                .background(Palette.sidebar)
        } detail: {
            ZStack {
                Palette.appBackground.ignoresSafeArea()

                VStack(spacing: 14) {
                    Image(systemName: "terminal")
                        .font(.ui(26, .semibold))
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 56, height: 56)
                        .card(fill: Palette.surfaceMuted)

                    Text("Ferv")
                        .font(.ui(22, .semibold))
                        .foregroundStyle(Palette.text)

                    if let repository = repositories.selectedRepository {
                        Text(repository.fullName)
                            .font(.ui(14, .medium))
                            .foregroundStyle(Palette.textSecondary)
                        Text(repository.localPath)
                            .font(.mono(11))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text(model.translate("No repository selected"))
                            .font(.ui(12))
                            .foregroundStyle(Palette.textSecondary)
                        Text(model.translate("Select or register a repository from the sidebar."))
                            .font(.ui(11))
                            .foregroundStyle(Palette.textMuted)
                    }

                    HStack(spacing: 8) {
                        Button { settingsOpen = true } label: {
                            Label(model.translate("Settings"), systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(PrimaryButtonStyle())

                        Button { model.toggleAppearance() } label: {
                            Label(model.translate("Toggle theme"), systemImage: model.isDark ? "sun.max" : "moon")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(.top, 4)
                }
                .padding(28)
                .card()
            }
        }
        .sheet(isPresented: $settingsOpen) {
            SettingsSheet()
                .environment(model)
                .preferredColorScheme(model.colorScheme)
        }
        .onChange(of: model.settings.language, initial: true) { _, language in
            repositories.language = language
        }
        .task { await repositories.refreshOpenCounts() }
    }
}
