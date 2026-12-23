import SwiftUI

/// Empty state / pre-launch draft composer / live terminal, depending on session status.
struct SessionPane: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem

    var body: some View {
        Group {
            if let session = store.sessions[item.id] {
                if session.status == .draft {
                    DraftComposer(item: item, session: session)
                        .transition(.opacity.combined(with: .offset(y: 8)))
                } else {
                    TerminalView(item: item, session: session)
                        .transition(.opacity)
                }
            } else {
                emptyState
            }
        }
        .animation(.easeOut(duration: 0.22), value: store.sessions[item.id]?.status)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "terminal")
                .font(.ui(14))
                .foregroundStyle(Palette.onPrimary)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.primary))
            if item.state != .open {
                Text(item.state == .merged ? store.t("Pull request is merged")
                     : item.type == .pr ? store.t("Pull request is closed") : store.t("Issue is closed"))
                    .font(.ui(13, .medium)).foregroundStyle(Palette.textStrong)
                if item.state == .closed {
                    Text(store.t("Reopen to assign a session.")).font(.ui(12)).foregroundStyle(Palette.textMuted)
                }
            } else {
                Text(store.t("No session assigned")).font(.ui(13, .medium)).foregroundStyle(Palette.textStrong)
                Button(store.t("Assign")) { withAnimation { store.openDraft(item.id) } }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Draft composer

struct DraftComposer: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem
    let session: AgentSession

    var body: some View {
        let saved = store.savedWorktrees[item.id]
        let collides = store.branchCollides(item.id)
        let canRun = !session.draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !collides

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                SessionStatusDot(status: .draft)
                Text(store.t("Prepare Session · #{{id}}", ["id": item.id])).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                Spacer()
                Button { store.settingsOpen = true } label: { Label(store.t("Templates"), systemImage: "slider.horizontal.3") }
                    .buttonStyle(SecondaryButtonStyle(size: .small))
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Palette.surfaceMuted)
            Divider()

            // Profile / branch / presets
            VStack(alignment: .leading, spacing: 10) {
                if item.type == .issue, let saved {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            SectionLabel(text: store.t("Saved Worktree Detected"))
                            Text("\(saved.path) (\(saved.branch))").font(.mono(10)).foregroundStyle(Palette.textMuted).lineLimit(1)
                        }
                        Spacer()
                        PillSegment(options: [PillOption(true, store.t("Reuse existing")), PillOption(false, store.t("New branch"))],
                                    selection: Binding(get: { session.reuseExistingWorktree },
                                                       set: { store.toggleWorktreeMode(item.id, reuse: $0) }))
                    }
                    .padding(.bottom, 10)
                    .overlay(alignment: .bottom) { Rectangle().fill(Palette.borderFaint).frame(height: 1) }
                }

                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel(text: store.t("CLI Profile")).frame(height: 16)
                        Picker("", selection: Binding(get: { session.profileId }, set: { store.updateDraft(item.id, profileId: $0) })) {
                            ForEach(store.profiles.filter { $0.enabled || $0.id == session.profileId }) { prof in
                                Text("\(prof.name) · \(prof.model)\(prof.badge.map { " (\(store.t($0)))" } ?? "")").tag(prof.id)
                            }
                        }
                        .labelsHidden()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            SectionLabel(text: session.reuseExistingWorktree ? store.t("Existing Branch")
                                         : session.isExistingBranch ? store.t("Existing PR Branch") : store.t("New Branch"))
                            Spacer()
                            if session.isExistingBranch {
                                Text(session.reuseExistingWorktree ? store.t("reuse") : store.t("checkout"))
                                    .font(.mono(10)).foregroundStyle(Palette.textFaint)
                            }
                        }
                        .frame(height: 16)
                        TextField("", text: Binding(get: { session.branch }, set: { store.updateDraft(item.id, branch: $0) }))
                            .disabled(session.isExistingBranch)
                            .fieldStyle(mono: true, height: 26, invalid: collides, readOnly: session.isExistingBranch)
                        if collides {
                            Text(store.t("Matches saved worktree branch. Use another name or reuse it."))
                                .font(.ui(10)).foregroundStyle(Palette.danger)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: store.t("Prompt Preset"))
                    FlowLayout(spacing: 6) {
                        ForEach(store.templates.filter { $0.target == item.type }) { tpl in
                            let active = session.presetId == tpl.id
                            Button(tpl.label) { withAnimation(.easeOut(duration: 0.15)) { store.selectPreset(item.id, tpl.id) } }
                                .buttonStyle(PresetButtonStyle(active: active))
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider()

            // Prompt editor
            VStack(spacing: 6) {
                HStack {
                    Text(store.t("Customize prompt before starting session"))
                    Spacer()
                    Text(store.t("{{count}} chars", ["count": session.draftPrompt.count])).font(.mono(11))
                        .contentTransition(.numericText())
                }
                .font(.ui(11)).foregroundStyle(Palette.textMuted)
                PromptEditor(text: Binding(get: { session.draftPrompt }, set: { store.updateDraft(item.id, prompt: $0) }),
                             placeholder: store.t("Write instructions for the CLI session..."))
                    .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxHeight: .infinity)

            Divider()
            HStack {
                Button(session.previousSession != nil ? store.t("Cancel") : store.t("Discard")) {
                    withAnimation { store.discardDraft(item.id) }
                }
                .buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button { withAnimation { store.runDraft(item.id) } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill").font(.ui(10))
                        Text(store.t("Run Session"))
                        Text("⌘↵").font(.mono(10)).opacity(0.75)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canRun)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Palette.surfaceMuted)
        }
        .background(Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border))
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.surface).shadow(color: .black.opacity(0.04), radius: 1, y: 1))
    }
}

struct PresetButtonStyle: ButtonStyle {
    let active: Bool
    func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, _ in
            configuration.label
                .font(.ui(12, .medium))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .foregroundStyle(active ? Palette.onPrimary : Palette.textSecondary)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Palette.primary : (hovering ? Palette.hover : Palette.surface)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? Palette.primary : Palette.border))
        }
    }
}

// MARK: - Live terminal (mock). Will be replaced by SwiftTerm + PTY.

struct TerminalView: View {
    @Environment(AppStore.self) private var store
    let item: WorkItem
    let session: AgentSession
    @State private var input = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        let prof = store.profile(session.profileId)

        VStack(spacing: 0) {
            // Status bar
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "terminal").font(.ui(10))
                    Text("\(prof.name) · \(prof.model)").fontWeight(.semibold)
                }
                .foregroundStyle(Term.bright)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(Term.chip))

                Text(session.worktreePath).foregroundStyle(Color(hex: Zinc.c400)).lineLimit(1).truncationMode(.middle)

                Label(session.branch, systemImage: "arrow.triangle.branch")
                    .font(.mono(10)).foregroundStyle(Term.text)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color(hex: Zinc.c900)))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Term.border))
                Spacer()
                HStack(spacing: 6) {
                    SessionStatusDot(status: session.status)
                    Text(store.t(SessionStatusDot.statusText(session.status)))
                }
                .font(.mono(10)).foregroundStyle(Term.text)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(Color(hex: Zinc.c900)))
                .overlay(Capsule().strokeBorder(Term.border))
            }
            .font(.mono(11))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Term.bar)
            .overlay(alignment: .bottom) { Rectangle().fill(Term.border).frame(height: 1) }

            // Output
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(session.lines) { line in
                            lineView(line).id(line.id)
                                .transition(.opacity.combined(with: .offset(y: 4)))
                        }
                        if session.status == .running {
                            HStack(spacing: 6) {
                                Circle().fill(Term.warn).frame(width: 7, height: 7).modifier(PulseModifier(active: true))
                                Text(store.t("Streaming output...")).font(.mono(11))
                            }
                            .foregroundStyle(Term.warn)
                            .padding(.top, 4)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .onChange(of: session.lines.count) {
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .animation(.easeOut(duration: 0.15), value: session.lines.count)

            if session.status == .waiting {
                HStack {
                    Text(store.t("Command awaiting confirmation")).font(.mono(11)).foregroundStyle(Color(hex: 0xFECDD3))
                    Spacer()
                    Button(store.t("Approve (y)")) { store.sendStdin(item.id, "y") }
                        .buttonStyle(TermButtonStyle(fill: Color(hex: 0x059669), hover: Color(hex: 0x10B981), text: .white))
                    Button(store.t("Deny (n)")) { store.sendStdin(item.id, "n") }
                        .buttonStyle(TermButtonStyle(fill: Term.chip, hover: Color(hex: Zinc.c700), text: Color(hex: Zinc.c200)))
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color(hex: 0x4C0519, alpha: 0.4))
                .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x881337, alpha: 0.6)).frame(height: 1) }
            }

            // Input
            HStack(spacing: 8) {
                Text("❯").font(.mono(12, .bold)).foregroundStyle(Term.success)
                TextField("", text: $input, prompt: Text(session.status == .stopped ? store.t("Session ended.")
                    : store.t("Type a command (y, n, ael check, git status, git diff, clear)...")).foregroundStyle(Term.faint))
                    .textFieldStyle(.plain)
                    .font(.mono(12))
                    .foregroundStyle(Term.bright)
                    .focused($inputFocused)
                    .disabled(session.status == .stopped)
                    .onSubmit(submit)
                Button(action: submit) {
                    Label(store.t("Send"), systemImage: "return").font(.mono(11))
                }
                .buttonStyle(TermButtonStyle(fill: Term.chip, hover: Color(hex: Zinc.c700), text: Color(hex: Zinc.c200)))
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || session.status == .stopped)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .overlay(alignment: .top) { Rectangle().fill(Term.border).frame(height: 1) }
        }
        .background(Term.bg)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Term.border))
        .environment(\.colorScheme, .dark)
        .onTapGesture { inputFocused = true }
        .onAppear { inputFocused = true }
    }

    private func submit() {
        let value = input.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        store.sendStdin(item.id, value)
        input = ""
    }

    @ViewBuilder
    private func lineView(_ line: TerminalLine) -> some View {
        let text = Text(line.text).font(.mono(12, line.kind == .cmd || line.kind == .prompt ? .semibold : .regular))
            .lineSpacing(3)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        switch line.kind {
        case .cmd: text.foregroundStyle(Term.bright)
        case .success: text.foregroundStyle(Term.success)
        case .warn: text.foregroundStyle(Term.warn)
        case .error: text.foregroundStyle(Term.error)
        case .prompt: text.foregroundStyle(Term.prompt)
        case .accent: text.foregroundStyle(Term.accent)
        case .dim: text.foregroundStyle(Term.dim)
        case .info: text.foregroundStyle(Term.text)
        case .diffAdd: text.foregroundStyle(Term.addText).padding(.horizontal, 14).background(Term.addBg).padding(.horizontal, -14)
        case .diffDel: text.foregroundStyle(Term.delText).padding(.horizontal, 14).background(Term.delBg).padding(.horizontal, -14)
        }
    }
}

struct TermButtonStyle: ButtonStyle {
    let fill: Color
    let hover: Color
    let text: Color
    func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, enabled in
            configuration.label
                .font(.mono(11, .medium))
                .foregroundStyle(text)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 4).fill(hovering ? hover : fill))
                .opacity(enabled ? 1 : 0.4)
        }
    }
}
