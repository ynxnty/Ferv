import DesignSystem
import Domain
import SwiftUI

struct RepositoryInstructionRow: Identifiable {
    let id = UUID()
    var repository: String
    var instructions: String
}

extension [RepositoryInstructionRow] {
    var instructionsByRepository: [String: String] {
        var result: [String: String] = [:]
        for row in self {
            let repository = row.repository.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !repository.isEmpty else { continue }
            result[repository] = row.instructions
        }
        return result
    }
}

struct TemplatesSettings: View {
    @Environment(SettingsModel.self) private var model
    @Binding var templates: [Language: [PromptTemplate]]
    @Binding var repositoryInstructions: [RepositoryInstructionRow]
    @State private var editingLanguage: Language = .en

    var body: some View {
        let language = editingLanguage
        let list = templates[language] ?? DefaultPromptTemplates.templates(for: language)
        VStack(alignment: .leading, spacing: 14) {
            Text(model.translate("Variables:") + " " + PromptRenderer.variables.map { "{{\($0)}}" }.joined(separator: " "))
                .font(.mono(11)).foregroundStyle(Palette.textMuted)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 6, fill: Palette.surfaceMuted)

            HStack {
                Text(model.translate("Edit templates for each language."))
                    .font(.ui(11)).foregroundStyle(Palette.textMuted)
                Spacer()
                PillSegment(options: [
                    PillOption(Language.en, "English"),
                    PillOption(Language.ja, "日本語"),
                ], selection: $editingLanguage, fontSize: 11)
            }

            ForEach(list) { template in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(template.label).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                        Spacer()
                        Badge(text: model.translate(template.target.label).uppercased(), variant: .secondary, size: 10)
                    }
                    PromptEditor(text: Binding(
                        get: { template.body },
                        set: { newValue in
                            if templates[language] == nil {
                                templates[language] = DefaultPromptTemplates.templates(for: language)
                            }
                            guard let index = templates[language]?.firstIndex(where: { $0.id == template.id }) else { return }
                            templates[language]?[index].body = newValue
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

            ForEach(Array(repositoryInstructions.enumerated()), id: \.element.id) { index, _ in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionLabel(text: model.translate("Repository"))
                        Spacer()
                        Button {
                            repositoryInstructions.remove(at: index)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(IconButtonStyle())
                        .help(model.translate("Remove"))
                    }
                    TextField("owner/name", text: $repositoryInstructions[index].repository)
                        .fieldStyle(mono: true)
                    PromptEditor(
                        text: $repositoryInstructions[index].instructions,
                        placeholder: model.translate("Additional instructions..."),
                        minHeight: 80,
                        fill: Palette.surfaceRaised
                    )
                }
                .padding(14)
                .card(fill: Palette.surfaceMuted.opacity(0.5))
            }

            Button {
                repositoryInstructions.append(RepositoryInstructionRow(repository: "", instructions: ""))
            } label: {
                Label(model.translate("Add repository"), systemImage: "plus")
            }
            .buttonStyle(SecondaryButtonStyle(size: .small))
        }
        .onAppear { editingLanguage = model.settings.language }
        .onChange(of: model.settings.language) { _, newLanguage in editingLanguage = newLanguage }
    }
}
