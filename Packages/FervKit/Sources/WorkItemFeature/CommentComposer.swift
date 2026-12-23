import DesignSystem
import Domain
import SwiftUI

/// Writes a comment, with a preview of its Markdown.
struct CommentComposer: View {
    @Environment(WorkItemModel.self) private var model
    let item: WorkItemID
    @State private var showsPreview = false

    var body: some View {
        let text = Binding(get: { model.commentDrafts[item] ?? "" }, set: { model.commentDrafts[item] = $0 })
        let isEmpty = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        VStack(spacing: 0) {
            HStack {
                PillSegment(
                    options: [PillOption(false, model.translate("Write")), PillOption(true, model.translate("Preview"))],
                    selection: $showsPreview
                )
                Spacer()
            }
            .padding(8)
            .background(Palette.surfaceMuted)
            Divider()

            if showsPreview {
                Group {
                    if isEmpty {
                        Text(model.translate("Nothing to preview")).italic().font(.ui(12)).foregroundStyle(Palette.textFaint)
                    } else {
                        MarkdownView(text.wrappedValue, size: 12)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                .padding(14)
            } else {
                PromptEditor(text: text, placeholder: model.translate("Leave a comment..."), minHeight: 84, fill: .clear, mono: false)
            }

            Divider()
            HStack(spacing: 10) {
                Text(model.translate(model.isOffline ? "Not available offline." : "Markdown supported"))
                    .font(.ui(11)).foregroundStyle(Palette.textFaint)
                Spacer()
                if model.changing.contains(item) { ProgressView().controlSize(.mini) }
                Button {
                    Task {
                        await model.postComment(on: item)
                        if model.commentDrafts[item] == nil { showsPreview = false }
                    }
                } label: {
                    Label(model.translate("Comment"), systemImage: "paperplane")
                }
                .buttonStyle(PrimaryButtonStyle(size: .small))
                .disabled(isEmpty || !model.canChange(item))
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Palette.surfaceMuted)
        }
        .card()
    }
}
