import DesignSystem
import Domain
import SwiftUI

/// The repository section of the sidebar.
public struct RepositorySidebarSection: View {
    @Environment(RepositoryModel.self) private var model
    @State private var registerOpen = false

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                SectionLabel(text: model.translate("Repositories"))
                Spacer()
                Button {
                    model.clearRegistrationError()
                    registerOpen = true
                } label: {
                    Image(systemName: "plus").font(.ui(11, .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.textMuted)
                .help(model.translate("Register repository"))
            }
            .padding(.horizontal, 10).padding(.bottom, 4)

            if model.repositories.isEmpty {
                Text(model.translate("No repositories yet."))
                    .font(.ui(11))
                    .foregroundStyle(Palette.textMuted)
                    .padding(.horizontal, 10).padding(.vertical, 6)
            } else {
                ForEach(model.repositories) { repository in
                    SidebarRow(
                        icon: "folder",
                        title: repository.name,
                        count: model.openCount(for: repository),
                        selected: model.isSelected(repository)
                    ) {
                        withAnimation(.easeOut(duration: 0.2)) { model.select(repository) }
                    }
                }
            }
        }
        .sheet(isPresented: $registerOpen) {
            RegisterRepositorySheet()
                .environment(model)
        }
    }
}
