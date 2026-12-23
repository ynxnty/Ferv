import DesignSystem
import Domain
import SwiftUI

/// Approves a pull request or requests changes, with a comment.
struct ReviewButton: View {
    @Environment(WorkItemModel.self) private var model
    let item: WorkItemDetail
    @State private var verdict: WorkItemReviewVerdict?

    var body: some View {
        let blocker = model.reviewBlocker(for: item)
        Menu {
            if let blocker { Section(blocker) { choices.disabled(true) } } else { choices }
        } label: {
            Text(model.translate("Review"))
        }
        .menuStyle(.button)
        .controlSize(.large)
        .fixedSize()
        .help(blocker ?? "")
        .sheet(item: $verdict) { ReviewSheet(item: item, verdict: $0) }
    }

    @ViewBuilder
    private var choices: some View {
        Button { verdict = .approved } label: { Label(model.translate("Approve PR"), systemImage: "checkmark.circle") }
        Button { verdict = .changesRequested } label: { Label(model.translate("Request changes"), systemImage: "exclamationmark.circle") }
    }
}

extension WorkItemReviewVerdict: Identifiable {
    public var id: String { rawValue }
}

struct ReviewSheet: View {
    @Environment(WorkItemModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: WorkItemDetail
    let verdict: WorkItemReviewVerdict

    /// Kept in the model, because opening another item, for example from a notification, removes this sheet.
    private var comment: String { model.reviewDrafts[item.id] ?? "" }
    private var approves: Bool { verdict == .approved }
    private var isEmpty: Bool { comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        DialogLayout(
            icon: approves ? "checkmark.circle" : "exclamationmark.circle",
            tone: approves ? .neutral : .warning,
            title: model.translate(approves ? "Approve #{{id}}?" : "Request changes on #{{id}}?", ["id": item.id.number]),
            message: item.title
        ) {
            PromptEditor(
                text: Binding(get: { comment }, set: { model.reviewDrafts[item.id] = $0 }),
                placeholder: model.translate(approves ? "Comment (optional)" : "Describe what should change (required)"),
                minHeight: 110, mono: false
            )
            if let failure = model.changeFailures[item.id] {
                Text(failure).font(.ui(11)).foregroundStyle(Palette.danger).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } actions: {
            Button(model.translate("Cancel")) { dismiss() }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(isEmpty ? .cancelAction : nil)
                .disabled(model.changing.contains(item.id))
            Button(model.translate(approves ? "Approve" : "Request changes")) {
                Task {
                    let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
                    if await model.submitReview(approves ? .approve(comment: text) : .requestChanges(comment: text), on: item) {
                        model.reviewDrafts[item.id] = nil
                        dismiss()
                    }
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!approves && isEmpty || !model.canChange(item.id))
        }
        .interactiveDismissDisabled(!isEmpty)
    }
}
