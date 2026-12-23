import DesignSystem
import Domain
import SwiftUI

/// The repository section of the sidebar.
public struct RepositorySidebar: View {
    @Environment(RepositoryModel.self) private var model
    @State private var registerOpen = false

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    SectionLabel(text: t("Repositories"))
                    Spacer()
                    Button {
                        model.clearRegistrationError()
                        registerOpen = true
                    } label: {
                        Image(systemName: "plus").font(.ui(11, .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.textMuted)
                    .help(t("Register repository"))
                }
                .padding(.horizontal, 10).padding(.bottom, 4)

                if model.repositories.isEmpty {
                    Text(t("No repositories yet."))
                        .font(.ui(11))
                        .foregroundStyle(Palette.textMuted)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                } else {
                    ForEach(model.repositories) { repository in
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { model.select(repository) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "folder").font(.ui(11)).frame(width: 14)
                                Text(repository.name).font(.ui(12, .medium)).lineLimit(1)
                                Spacer()
                                Text("\(model.openCount(for: repository))")
                                    .font(.mono(11))
                                    .foregroundStyle(Palette.textMuted)
                                    .contentTransition(.numericText())
                            }
                            .foregroundStyle(model.selectedRepositoryID == repository.id ? Palette.text : Palette.textMuted)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                        }
                        .buttonStyle(RowButtonStyle(selected: model.selectedRepositoryID == repository.id))
                    }
                }
            }
            .padding(10)
        }
        .scrollIndicators(.never)
        .sheet(isPresented: $registerOpen) {
            RegisterRepositorySheet()
                .environment(model)
        }
    }

    private func t(_ text: String) -> String {
        I18n.translate(model.language, text)
    }
}
