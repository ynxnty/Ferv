import SwiftUI

struct SettingsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var tab = "general"
    @State private var draftProfiles: [AgentProfile] = []
    @State private var draftTemplates: [Language: [PromptTemplate]] = [:]
    @State private var loaded = false

    private var canSave: Bool { draftProfiles.contains(where: \.enabled) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t("Devin CLI & Prompt Templates")).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                    Text(store.t("Configure Devin CLI authentication, execution defaults, and prompts."))
                        .font(.ui(12)).foregroundStyle(Palette.textMuted)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle())
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            Divider()

            HStack(spacing: 16) {
                tabButton("general", store.t("General"))
                tabButton("providers", store.t("Devin CLI"))
                tabButton("templates", store.t("Prompt Templates"))
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 10)
            .background(Palette.surfaceMuted)
            Divider()

            ScrollView {
                Group {
                    switch tab {
                    case "general": GeneralSettings()
                    case "templates": templatesView
                    default: ProviderSettings(profiles: $draftProfiles)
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
                    Text(store.t("Enable Devin CLI to save.")).font(.ui(11)).foregroundStyle(Palette.danger)
                }
                Spacer()
                Button(store.t("Cancel")) { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(store.t("Save Changes")) {
                    store.profiles = draftProfiles
                    store.templatesByLanguage = draftTemplates
                    dismiss()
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
            draftProfiles = store.profiles
            draftTemplates = store.templatesByLanguage
            loaded = true
        }
    }

    private func tabButton(_ id: String, _ title: String) -> some View {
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

    private var templatesView: some View {
        let lang = store.language
        let list = draftTemplates[lang] ?? []
        return VStack(alignment: .leading, spacing: 14) {
            Text(store.t("Variables:") + " {{id}} {{title}} {{description}} {{branch}} {{target_branch}} {{ci_summary}} {{latest_review}}")
                .font(.mono(11)).foregroundStyle(Palette.textMuted)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 6, fill: Palette.surfaceMuted)

            ForEach(list) { tpl in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(tpl.label).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                        Spacer()
                        Badge(text: store.t(tpl.target.rawValue).uppercased(), variant: .secondary, size: 10)
                    }
                    PromptEditor(text: Binding(
                        get: { tpl.body },
                        set: { newValue in
                            guard let idx = draftTemplates[lang]?.firstIndex(where: { $0.id == tpl.id }) else { return }
                            draftTemplates[lang]?[idx].body = newValue
                        }), minHeight: 96, fill: Palette.surfaceRaised)
                }
                .padding(14)
                .card(fill: Palette.surfaceMuted.opacity(0.5))
            }
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.t("Language")).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                Text(store.t("Choose the display language for the app and prompt templates."))
                    .font(.ui(12)).foregroundStyle(Palette.textMuted)
            }
            HStack(spacing: 8) {
                languageOption(.en, title: "English", subtitle: "English")
                languageOption(.ja, title: "日本語", subtitle: "Japanese")
            }
            Text(store.t("Prompt template labels and default prompt bodies follow this setting."))
                .font(.ui(11)).foregroundStyle(Palette.textMuted)
        }
        .padding(16)
        .frame(maxWidth: 640, alignment: .leading)
        .card()
    }

    private func languageOption(_ lang: Language, title: String, subtitle: String) -> some View {
        let active = store.language == lang
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { store.setLanguage(lang) }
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
}

// MARK: - Devin CLI provider settings (detection / auth / defaults are mocked)

struct ProviderSettings: View {
    enum CLIState { case checking, installed, missing }
    enum AuthState { case signedOut, signingIn, signedIn }
    enum TestState { case idle, testing, success }

    @Environment(AppStore.self) private var store
    @Binding var profiles: [AgentProfile]
    @State private var cliState: CLIState = .checking
    @State private var authState: AuthState = .signedOut
    @State private var manualTokenOpen = false
    @State private var manualToken = ""
    @State private var advancedOpen = false
    @State private var testState: TestState = .idle

    private var selected: Binding<AgentProfile> {
        Binding(get: { profiles.first ?? MockData.defaultProfiles[0] },
                set: { if !profiles.isEmpty { profiles[0] = $0; testState = .idle } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                HStack(spacing: 12) {
                    Image(systemName: "terminal").font(.ui(14)).foregroundStyle(Palette.textSecondary)
                        .frame(width: 40, height: 40)
                        .card(fill: Palette.surfaceMuted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selected.wrappedValue.name).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                        Text(store.t("Cognition's local coding agent")).font(.ui(12)).foregroundStyle(Palette.textMuted)
                    }
                }
                Spacer()
                Toggle(store.t("Enabled"), isOn: selected.enabled).toggleStyle(.checkbox).font(.ui(12))
            }

            HStack(alignment: .top, spacing: 12) {
                cliSection.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                authSection.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .fixedSize(horizontal: false, vertical: true)

            defaultsSection
            advancedSection
        }
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            withAnimation { cliState = .installed }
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
                sectionHeader("terminal", store.t("CLI installation"))
                Spacer()
                statusChip(cliState == .checking ? store.t("Checking…") : cliState == .installed ? store.t("Installed") : store.t("Not found"),
                           positive: cliState == .installed, warning: cliState != .installed)
                    .id(cliState == .installed)
            }
            if cliState == .missing {
                Text(store.t("Install Devin CLI, then check again.")).font(.ui(11)).foregroundStyle(Palette.textMuted)
                codeBlock("brew install --cask devin-cli")
            } else {
                Text(store.t("The desktop app will use this CLI to start local agent sessions.")).font(.ui(11)).foregroundStyle(Palette.textMuted)
                codeBlock("\(selected.wrappedValue.binary) --version")
            }
            Button {
                cliState = .checking
                testState = .idle
                Task {
                    try? await Task.sleep(for: .milliseconds(650))
                    withAnimation { cliState = .installed }
                }
            } label: {
                Label(store.t("Check again"), systemImage: "arrow.clockwise")
                    .symbolEffect(.rotate, isActive: cliState == .checking)
            }
            .buttonStyle(SecondaryButtonStyle(size: .small))
            .disabled(cliState == .checking)
        }
        .padding(16)
        .card()
    }

    private func signIn() {
        guard cliState == .installed else { return }
        authState = .signingIn
        testState = .idle
        Task {
            try? await Task.sleep(for: .milliseconds(1200))
            withAnimation(.spring(response: 0.3)) {
                authState = .signedIn
                manualTokenOpen = false
                manualToken = ""
            }
        }
    }

    private var authSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionHeader("checkmark.shield", store.t("Authentication"))
                Spacer()
                statusChip(authState == .signedIn ? store.t("Connected") : authState == .signingIn ? store.t("Signing in") : store.t("Not connected"),
                           positive: authState == .signedIn)
                    .id(authState)
            }

            if authState == .signedIn {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t("Connected to Devin")).font(.ui(12, .medium)).foregroundStyle(Palette.successText)
                    Text(store.t("developer@example.com · Credentials managed by Devin CLI")).font(.ui(11))
                        .foregroundStyle(Palette.successText.opacity(0.8))
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(Palette.successBg))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.successBorder))

                HStack(spacing: 8) {
                    Button {
                        testState = .testing
                        Task {
                            try? await Task.sleep(for: .milliseconds(700))
                            withAnimation { testState = .success }
                        }
                    } label: {
                        Label(testState == .testing ? store.t("Testing…") : store.t("Test connection"), systemImage: "arrow.clockwise")
                            .symbolEffect(.rotate, isActive: testState == .testing)
                    }
                    .buttonStyle(PrimaryButtonStyle(size: .small))
                    .disabled(testState == .testing)

                    Button {
                        withAnimation { authState = .signedOut; testState = .idle }
                    } label: { Label(store.t("Sign out"), systemImage: "rectangle.portrait.and.arrow.right") }
                        .buttonStyle(SecondaryButtonStyle(size: .small))
                }
                if testState == .success {
                    Label(store.t("Connection successful. Devin CLI is ready."), systemImage: "checkmark.circle.fill")
                        .font(.ui(11)).foregroundStyle(Palette.success)
                        .transition(.opacity.combined(with: .offset(y: 4)))
                }
            } else {
                Text(store.t("Sign in with your Devin account. A browser window will open to complete authentication."))
                    .font(.ui(11)).foregroundStyle(Palette.textMuted).fixedSize(horizontal: false, vertical: true)
                Button(action: signIn) {
                    HStack(spacing: 6) {
                        Image(systemName: authState == .signingIn ? "arrow.clockwise" : "arrow.right.circle")
                            .symbolEffect(.rotate, isActive: authState == .signingIn)
                        Text(authState == .signingIn ? store.t("Completing sign-in…") : store.t("Sign in with browser"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(cliState != .installed || authState == .signingIn)

                Button { withAnimation(.easeOut(duration: 0.18)) { manualTokenOpen.toggle() } } label: {
                    Label(store.t("Use a manual token"), systemImage: "key").font(.ui(11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.textMuted)

                if manualTokenOpen {
                    VStack(alignment: .leading, spacing: 8) {
                        SecureField(store.t("Paste your Devin token"), text: $manualToken).fieldStyle(mono: true)
                        Button(store.t("Connect with token"), action: signIn)
                            .buttonStyle(SecondaryButtonStyle(size: .small))
                            .disabled(manualToken.trimmingCharacters(in: .whitespaces).isEmpty || cliState != .installed)
                    }
                    .padding(10)
                    .card(radius: 6, fill: Palette.surfaceMuted)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Text(store.t("Your Devin role must include the “Use Devin CLI” permission."))
                    .font(.ui(10)).foregroundStyle(Palette.textFaint)
            }
        }
        .padding(16)
        .card()
        .animation(.easeOut(duration: 0.2), value: authState)
    }

    private var defaultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.t("Execution defaults")).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                Text(store.t("Used when starting a new Devin session from a pull request or issue.")).font(.ui(11)).foregroundStyle(Palette.textMuted)
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: store.t("Default Model"))
                    TextField("", text: selected.model).fieldStyle(mono: true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: store.t("Permission Mode"))
                    Picker("", selection: selected.permissionMode) {
                        ForEach(DevinPermissionMode.allCases) { Text(store.t($0.label)).tag($0) }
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
                        Text(store.t("Advanced settings")).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                        Text(store.t("Executable path, argument template, and command preview")).font(.ui(11)).foregroundStyle(Palette.textMuted)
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
                            SectionLabel(text: store.t("CLI Binary"))
                            TextField("", text: selected.binary).fieldStyle(mono: true)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            SectionLabel(text: store.t("Arguments Template"))
                            TextField("", text: selected.argsTemplate).fieldStyle(mono: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        SectionLabel(text: store.t("Command Preview"))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Palette.surfaceMuted)
                        Divider()
                        Text(Formatting.buildCliCommand(selected.wrappedValue, promptFile: "/tmp/prompt-412.md"))
                            .font(.mono(11)).foregroundStyle(Palette.textSecondary)
                            .padding(12).textSelection(.enabled)
                    }
                    .card(radius: 6)
                    Text(store.t("Placeholders: {{model}}, {{permission_mode}}, and {{prompt_file}}. Authentication is handled by Devin CLI; this app does not read or store your token."))
                        .font(.ui(10)).foregroundStyle(Palette.textFaint)
                }
                .padding(16)
                .transition(.opacity)
            }
        }
        .card()
    }
}
