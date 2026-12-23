import AppKit
import DesignSystem
import Domain
import SwiftUI

/// Registers a GitHub repository together with its local clone.
public struct RegisterRepositorySheet: View {
    @Environment(RepositoryModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var slug = ""
    @State private var localPath = "~/dev/"
    @State private var isSubmitting = false

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "folder.badge.plus")
                    .font(.ui(13))
                    .foregroundStyle(Palette.textStrong)
                    .frame(width: 32, height: 32)
                    .card(fill: Palette.subtle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.translate("Register Repository")).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                    Text(model.translate("Connect a repository and its local path for worktrees."))
                        .font(.ui(12)).foregroundStyle(Palette.textMuted)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle())
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(model.translate("Repository URL or slug"))
                    .font(.ui(12, .medium)).foregroundStyle(Palette.textSecondary)
                TextField("acme-corp/mobile-app", text: $slug)
                    .fieldStyle(height: 34)
                    .onChange(of: slug) { _, _ in model.clearRegistrationError() }
            }

            VStack(alignment: .leading, spacing: 6) {
                Label(model.translate("Local Path"), systemImage: "folder")
                    .font(.ui(12, .medium)).foregroundStyle(Palette.textSecondary)
                HStack(spacing: 8) {
                    TextField("~/dev/mobile-app", text: $localPath)
                        .fieldStyle(mono: true, height: 34)
                        .onChange(of: localPath) { _, _ in model.clearRegistrationError() }
                    Button(model.translate("Choose…")) { chooseFolder() }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }

            if let message = model.registrationErrorMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.ui(11))
                    .foregroundStyle(Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }

            HStack {
                Spacer()
                Button(model.translate("Cancel")) { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button {
                    submit()
                } label: {
                    Text(isSubmitting ? model.translate("Registering…") : model.translate("Register"))
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(isSubmitting
                    || slug.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || localPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 460)
        .background(Palette.surface)
        .onAppear { model.clearRegistrationError() }
    }

    private func submit() {
        guard !isSubmitting else { return }
        isSubmitting = true
        Task {
            let registered = await model.register(input: slug, localPath: localPath)
            isSubmitting = false
            if registered { dismiss() }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            localPath = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }
}
