import DesignSystem
import Domain
import SwiftUI

public struct SettingsSheet: View {
    @Environment(SettingsModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var tab: Tab = .general

    public init() {}

    enum Tab: String {
        case general
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.translate("Devin CLI & Prompt Templates")).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                    Text(model.translate("Configure Devin CLI authentication, execution defaults, and prompts."))
                        .font(.ui(12)).foregroundStyle(Palette.textMuted)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle())
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            Divider()

            HStack(spacing: 16) {
                tabButton(.general, model.translate("General"))
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 10)
            .background(Palette.surfaceMuted)
            Divider()

            ScrollView {
                Group {
                    switch tab {
                    case .general: GeneralSettings()
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(tab)
                .transition(.opacity)
            }
            .animation(.easeOut(duration: 0.15), value: tab)

            Divider()
            HStack {
                Spacer()
                Button(model.translate("Done")) { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Palette.surfaceMuted)
        }
        .frame(width: 880, height: 640)
        .background(Palette.surface)
    }

    private func tabButton(_ id: Tab, _ title: String) -> some View {
        Button { tab = id } label: {
            VStack(spacing: 8) {
                Text(title).font(.ui(12, .medium)).foregroundStyle(tab == id ? Palette.text : Palette.textMuted)
                Rectangle().fill(tab == id ? Palette.text : .clear).frame(height: 2)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct GeneralSettings: View {
    @Environment(SettingsModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.translate("Language")).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                Text(model.translate("Choose the display language for the app and prompt templates."))
                    .font(.ui(12)).foregroundStyle(Palette.textMuted)
            }
            HStack(spacing: 8) {
                languageOption(.en, title: "English", subtitle: "English")
                languageOption(.ja, title: "日本語", subtitle: "Japanese")
            }
            Text(model.translate("Prompt template labels and default prompt bodies follow this setting."))
                .font(.ui(11)).foregroundStyle(Palette.textMuted)

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text(model.translate("Appearance")).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                Text(model.translate("Choose the app appearance."))
                    .font(.ui(12)).foregroundStyle(Palette.textMuted)
            }
            HStack(spacing: 8) {
                appearanceOption(.light, title: model.translate("Light"), icon: "sun.max")
                appearanceOption(.dark, title: model.translate("Dark"), icon: "moon")
            }
        }
        .padding(16)
        .frame(maxWidth: 640, alignment: .leading)
        .card()
    }

    private func languageOption(_ lang: Language, title: String, subtitle: String) -> some View {
        let active = model.settings.language == lang
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { model.setLanguage(lang) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ui(12, .medium)).foregroundStyle(Palette.textStrong)
                    Text(subtitle).font(.ui(11)).foregroundStyle(Palette.textMuted)
                }
                Spacer()
                if active { Image(systemName: "checkmark").foregroundStyle(Palette.textStrong) }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(active ? Palette.surfaceMuted : Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? Palette.text : Palette.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func appearanceOption(_ appearance: Appearance, title: String, icon: String) -> some View {
        let active = model.settings.appearance == appearance
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { model.setAppearance(appearance) }
        } label: {
            HStack {
                Image(systemName: icon).font(.ui(12)).foregroundStyle(Palette.textSecondary)
                Text(title).font(.ui(12, .medium)).foregroundStyle(Palette.textStrong)
                Spacer()
                if active { Image(systemName: "checkmark").foregroundStyle(Palette.textStrong) }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(active ? Palette.surfaceMuted : Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? Palette.text : Palette.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
