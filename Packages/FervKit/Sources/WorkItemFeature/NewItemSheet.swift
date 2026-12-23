import DesignSystem
import Domain
import SwiftUI

/// Writes and creates an issue or pull request.
public struct NewItemSheet: View {
    @Bindable private var model: NewItemModel
    @Environment(\.dismiss) private var dismiss
    private let onCreated: (WorkItemID) -> Void

    public init(model: NewItemModel, onCreated: @escaping (WorkItemID) -> Void) {
        self.model = model
        self.onCreated = onCreated
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.translate(model.kind == .issue ? "New Issue" : "New Pull Request"))
                    .font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                Text(model.repository.fullName).font(.mono(11)).foregroundStyle(Palette.textMuted)
            }
            if model.kind == .pullRequest {
                HStack(alignment: .bottom, spacing: 10) {
                    branchPicker("Merge from", selection: $model.source)
                    Image(systemName: "arrow.right").font(.ui(11)).foregroundStyle(Palette.textFaint).padding(.bottom, 7)
                    branchPicker("Merge into", selection: $model.target)
                }
            }
            field("Title") { TextField("", text: $model.title).fieldStyle() }
            field("Description") {
                PromptEditor(text: $model.body, placeholder: model.translate("Markdown supported"), minHeight: 180, mono: false)
            }
            if let failure = model.failure {
                HStack {
                    Text(failure).font(.ui(11)).foregroundStyle(Palette.danger).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.kind == .pullRequest, model.branches == nil {
                        Button(model.translate("Try again")) { Task { await model.loadBranches() } }
                            .buttonStyle(SecondaryButtonStyle(size: .small))
                    }
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(model.translate("Cancel")) { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                    // Esc must not throw away text.
                    .keyboardShortcut(model.isEmpty ? .cancelAction : nil)
                    .disabled(model.isSubmitting)
                Button {
                    Task {
                        guard let id = await model.submit() else { return }
                        dismiss()
                        onCreated(id)
                    }
                } label: {
                    HStack(spacing: 6) {
                        if model.isSubmitting { ProgressView().controlSize(.mini) }
                        Text(model.translate("Create"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!model.canSubmit)
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(Palette.surface)
        .interactiveDismissDisabled(!model.isEmpty || model.isSubmitting)
        .task { await model.loadBranches() }
    }

    private func branchPicker(_ label: String, selection: Binding<String>) -> some View {
        field(label) {
            Picker("", selection: selection) {
                if selection.wrappedValue.isEmpty { Text(model.translate("Choose a branch")).tag("") }
                ForEach(model.branches?.names ?? [], id: \.self) { Text(verbatim: $0).tag($0) }
            }
            .labelsHidden()
            .disabled(model.branches == nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func field(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionLabel(text: model.translate(label))
            content()
        }
    }
}
