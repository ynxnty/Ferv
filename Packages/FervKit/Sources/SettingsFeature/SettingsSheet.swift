import DesignSystem
import Domain
import SwiftUI

public struct SettingsSheet: View {
    @Environment(SettingsModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var tab: Tab = .general
    @State private var draftProfile: CLIProfile = .devinCLI
    @State private var draftTemplates: [Language: [PromptTemplate]] = [:]
    @State private var draftRepositoryInstructions: [RepositoryInstructionRow] = []
    @State private var loaded = false

    public init() {}

    enum Tab {
        case general
        case devinCLI
        case templates
    }

    private var canSave: Bool { draftProfile.enabled }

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
                tabButton(.devinCLI, model.translate("Devin CLI"))
                tabButton(.templates, model.translate("Prompt Templates"))
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 10)
            .background(Palette.surfaceMuted)
            Divider()

            ScrollView {
                Group {
                    switch tab {
                    case .general: GeneralSettings()
                    case .devinCLI: DevinCLISettings(profile: $draftProfile)
                    case .templates: templatesView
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
                if !canSave {
                    Text(model.translate("Enable Devin CLI to save.")).font(.ui(11)).foregroundStyle(Palette.danger)
                }
                Spacer()
                Button(model.translate("Cancel")) { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(model.translate("Save Changes")) {
                    Task {
                        await model.save(
                            profile: draftProfile,
                            templates: draftTemplates,
                            repositoryInstructions: repositoryInstructionsDictionary
                        )
                        dismiss()
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Palette.surfaceMuted)
        }
        .frame(width: 880, height: 640)
        .background(Palette.surface)
        .onAppear {
            guard !loaded else { return }
            draftProfile = model.settings.cliProfile
            draftTemplates = model.settings.templates
            draftRepositoryInstructions = model.settings.repositoryInstructions
                .sorted { $0.key < $1.key }
                .map { RepositoryInstructionRow(repository: $0.key, instructions: $0.value) }
            loaded = true
        }
        .task { await model.refreshCLI() }
    }

    private var repositoryInstructionsDictionary: [String: String] {
        var result: [String: String] = [:]
        for row in draftRepositoryInstructions {
            let repository = row.repository.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !repository.isEmpty else { continue }
            result[repository] = row.instructions
        }
        return result
    }

    private var templatesView: some View {
        let language = model.settings.language
        let list = draftTemplates[language] ?? []
        return VStack(alignment: .leading, spacing: 14) {
            Text(model.translate("Variables:") + " {{id}} {{title}} {{description}} {{branch}} {{target_branch}} {{ci_summary}} {{latest_review}}")
                .font(.mono(11)).foregroundStyle(Palette.textMuted)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 6, fill: Palette.surfaceMuted)

            Text(model.translate("Edit templates for the current display language."))
                .font(.ui(11)).foregroundStyle(Palette.textMuted)

            ForEach(list) { template in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(template.label).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                        Spacer()
                        Badge(text: model.translate(template.target.rawValue).uppercased(), variant: .secondary, size: 10)
                    }
                    PromptEditor(text: Binding(
                        get: { template.body },
                        set: { newValue in
                            guard let index = draftTemplates[language]?.firstIndex(where: { $0.id == template.id }) else { return }
                            draftTemplates[language]?[index].body = newValue
                        }
                    ), minHeight: 96, fill: Palette.surfaceRaised)
                }
                .padding(14)
                .card(fill: Palette.surfaceMuted.opacity(0.5))
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text(model.translate("Repository Additional Instructions")).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                Text(model.translate("Additional instructions are appended to the end of prompts for this repository."))
                    .font(.ui(12)).foregroundStyle(Palette.textMuted)
            }

            ForEach(Array(draftRepositoryInstructions.enumerated()), id: \.element.id) { index, _ in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionLabel(text: model.translate("Repository"))
                        Spacer()
                        Button {
                            draftRepositoryInstructions.remove(at: index)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(IconButtonStyle())
                        .help(model.translate("Remove"))
                    }
                    TextField("owner/name", text: $draftRepositoryInstructions[index].repository)
                        .fieldStyle(mono: true)
                    PromptEditor(
                        text: $draftRepositoryInstructions[index].instructions,
                        placeholder: model.translate("Additional instructions..."),
                        minHeight: 80,
                        fill: Palette.surfaceRaised
                    )
                }
                .padding(14)
                .card(fill: Palette.surfaceMuted.opacity(0.5))
            }

            Button {
                draftRepositoryInstructions.append(RepositoryInstructionRow(repository: "", instructions: ""))
            } label: {
                Label(model.translate("Add repository"), systemImage: "plus")
            }
            .buttonStyle(SecondaryButtonStyle(size: .small))
        }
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

private struct RepositoryInstructionRow: Identifiable {
    let id = UUID()
    var repository: String
    var instructions: String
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

struct DevinCLISettings: View {
    @Environment(SettingsModel.self) private var model
    @Binding var profile: CLIProfile
    @State private var advancedOpen = false

    private var isInstalled: Bool {
        if case .installed = model.cliStatus { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                HStack(spacing: 12) {
                    Image(systemName: "terminal").font(.ui(14)).foregroundStyle(Palette.textSecondary)
                        .frame(width: 40, height: 40)
                        .card(fill: Palette.surfaceMuted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                        Text(model.translate("Cognition's local coding agent")).font(.ui(12)).foregroundStyle(Palette.textMuted)
                    }
                }
                Spacer()
                Toggle(model.translate("Enabled"), isOn: $profile.enabled).toggleStyle(.checkbox).font(.ui(12))
            }

            HStack(alignment: .top, spacing: 12) {
                cliSection.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                authSection.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .fixedSize(horizontal: false, vertical: true)

            defaultsSection
            advancedSection
        }
    }

    private func statusChip(_ text: String, positive: Bool, warning: Bool = false) -> some View {
        HStack(spacing: 4) {
            if positive { Image(systemName: "checkmark.circle.fill").font(.ui(10)) }
            Text(text)
        }
        .font(.ui(10, .medium))
        .padding(.horizontal, 8).padding(.vertical, 2)
        .foregroundStyle(positive ? Palette.successText : (warning ? Palette.warningText : Palette.textMuted))
        .background(Capsule().fill(positive ? Palette.successBg : (warning ? Palette.warningBg : Palette.subtle)))
        .transition(.scale(scale: 0.85).combined(with: .opacity))
    }

    private func sectionHeader(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.ui(11)).foregroundStyle(Palette.textMuted)
            Text(title).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
        }
    }

    private func codeBlock(_ text: String) -> some View {
        Text(text).font(.mono(11)).foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: 6, fill: Palette.surfaceMuted)
            .textSelection(.enabled)
    }

    private var cliSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionHeader("terminal", model.translate("CLI installation"))
                Spacer()
                switch model.cliStatus {
                case .checking:
                    statusChip(model.translate("Checking…"), positive: false)
                case .installed:
                    statusChip(model.translate("Installed"), positive: true)
                case .notInstalled:
                    statusChip(model.translate("Not found"), positive: false, warning: true)
                }
            }
            if model.cliStatus == .notInstalled {
                Text(model.translate("Install Devin CLI, then check again.")).font(.ui(11)).foregroundStyle(Palette.textMuted)
                codeBlock("brew install --cask devin-cli")
            } else {
                Text(model.translate("The desktop app will use this CLI to start local agent sessions.")).font(.ui(11)).foregroundStyle(Palette.textMuted)
                if case .installed(let path) = model.cliStatus {
                    codeBlock(path)
                } else {
                    codeBlock("\(profile.binary) --version")
                }
            }
            Button {
                Task { await model.refreshCLI() }
            } label: {
                Label(model.translate("Check again"), systemImage: "arrow.clockwise")
                    .symbolEffect(.rotate, isActive: model.cliStatus == .checking)
            }
            .buttonStyle(SecondaryButtonStyle(size: .small))
            .disabled(model.cliStatus == .checking)
        }
        .padding(16)
        .card()
    }

    private var authChipText: String {
        if model.isSigningIn { return model.translate("Signing in") }
        switch model.authStatus {
        case .signedIn: return model.translate("Connected")
        case .unknown, .signedOut: return model.translate("Not connected")
        }
    }

    private var authSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionHeader("checkmark.shield", model.translate("Authentication"))
                Spacer()
                statusChip(authChipText, positive: model.authStatus == .signedIn && !model.isSigningIn)
                    .id(authChipText)
            }

            if model.authStatus == .signedIn {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.translate("Connected to Devin")).font(.ui(12, .medium)).foregroundStyle(Palette.successText)
                    Text(model.translate("Credentials managed by Devin CLI")).font(.ui(11))
                        .foregroundStyle(Palette.successText.opacity(0.8))
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(Palette.successBg))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.successBorder))

                HStack(spacing: 8) {
                    Button {
                        Task { await model.testConnection() }
                    } label: {
                        Label(
                            model.connectionTest == .testing ? model.translate("Testing…") : model.translate("Test connection"),
                            systemImage: "arrow.clockwise"
                        )
                        .symbolEffect(.rotate, isActive: model.connectionTest == .testing)
                    }
                    .buttonStyle(PrimaryButtonStyle(size: .small))
                    .disabled(model.connectionTest == .testing)

                    Button {
                        Task { await model.signOut() }
                    } label: {
                        Label(model.translate("Sign out"), systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .buttonStyle(SecondaryButtonStyle(size: .small))
                }
                switch model.connectionTest {
                case .success:
                    Label(model.translate("Connection successful. Devin CLI is ready."), systemImage: "checkmark.circle.fill")
                        .font(.ui(11)).foregroundStyle(Palette.success)
                        .transition(.opacity.combined(with: .offset(y: 4)))
                case .failure(let message):
                    Label(model.translate("Connection failed.") + " " + message, systemImage: "xmark.circle.fill")
                        .font(.ui(11)).foregroundStyle(Palette.danger)
                case .idle, .testing:
                    EmptyView()
                }
            } else {
                Text(model.translate("Sign in with your Devin account in the terminal. Ferv does not receive or store your token."))
                    .font(.ui(11)).foregroundStyle(Palette.textMuted).fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await model.signIn() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: model.isSigningIn ? "arrow.clockwise" : "arrow.right.circle")
                            .symbolEffect(.rotate, isActive: model.isSigningIn)
                        Text(model.isSigningIn ? model.translate("Completing sign-in…") : model.translate("Sign in"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!isInstalled || model.isSigningIn)

                if model.signInFailed {
                    Label(model.translate("Sign-in was not completed."), systemImage: "xmark.circle.fill")
                        .font(.ui(11)).foregroundStyle(Palette.danger)
                }

                Text(model.translate("Your Devin role must include the “Use Devin CLI” permission."))
                    .font(.ui(10)).foregroundStyle(Palette.textFaint)
            }
        }
        .padding(16)
        .card()
        .animation(.easeOut(duration: 0.2), value: model.authStatus)
    }

    private var defaultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.translate("Execution defaults")).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                Text(model.translate("Used when starting a new Devin session from a pull request or issue.")).font(.ui(11)).foregroundStyle(Palette.textMuted)
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: model.translate("Default Model"))
                    TextField("", text: $profile.model).fieldStyle(mono: true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: model.translate("Permission Mode"))
                    Picker("", selection: $profile.permissionMode) {
                        ForEach(PermissionMode.allCases) { Text(model.translate($0.label)).tag($0) }
                    }
                    .labelsHidden()
                }
            }
        }
        .padding(16)
        .card()
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.2)) { advancedOpen.toggle() } } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.translate("Advanced settings")).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                        Text(model.translate("Executable path, argument template, and command preview")).font(.ui(11)).foregroundStyle(Palette.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.down").foregroundStyle(Palette.textFaint)
                        .rotationEffect(.degrees(advancedOpen ? 180 : 0))
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .buttonStyle(RowButtonStyle(cornerRadius: 0))

            if advancedOpen {
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionLabel(text: model.translate("CLI Binary"))
                            TextField("", text: $profile.binary).fieldStyle(mono: true)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            SectionLabel(text: model.translate("Arguments Template"))
                            TextField("", text: $profile.argsTemplate).fieldStyle(mono: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        SectionLabel(text: model.translate("Command Preview"))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Palette.surfaceMuted)
                        Divider()
                        Text(model.commandPreview(for: profile))
                            .font(.mono(11)).foregroundStyle(Palette.textSecondary)
                            .padding(12).textSelection(.enabled)
                    }
                    .card(radius: 6)
                    Text(model.translate("Placeholders: {{model}}, {{permission_mode}}, and {{prompt_file}}. Authentication is handled by Devin CLI; this app does not read or store your token."))
                        .font(.ui(10)).foregroundStyle(Palette.textFaint)
                }
                .padding(16)
                .transition(.opacity)
            }
        }
        .card()
    }
}
