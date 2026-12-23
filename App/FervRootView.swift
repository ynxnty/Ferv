import DesignSystem
import SettingsFeature
import SwiftUI

struct FervRootView: View {
    @Environment(SettingsModel.self) private var model
    @State private var settingsOpen = false

    var body: some View {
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

                Text(model.translate("Cognition's local coding agent"))
                    .font(.ui(12))
                    .foregroundStyle(Palette.textMuted)

                HStack(spacing: 8) {
                    Button { settingsOpen = true } label: {
                        Label(model.translate("Settings"), systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Button { model.toggleAppearance() } label: {
                        Label(model.translate("Toggle theme"), systemImage: model.settings.appearance == .dark ? "sun.max" : "moon")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.top, 4)
            }
            .padding(28)
            .card()
        }
        .sheet(isPresented: $settingsOpen) {
            SettingsSheet()
                .environment(model)
                .preferredColorScheme(model.settings.appearance.colorScheme)
        }
    }
}
