import DesignSystem
import Domain
import SwiftUI

/// Switches the list between pull requests and issues.
public struct WorkItemSidebarSection: View {
    @Environment(WorkItemModel.self) private var model

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionLabel(text: model.translate("Work")).padding(.horizontal, 10).padding(.bottom, 4)
            row(.pullRequest, icon: "arrow.triangle.pull")
            row(.issue, icon: "circle.circle")
        }
    }

    private func row(_ kind: WorkItemKind, icon: String) -> some View {
        SidebarRow(
            icon: icon,
            title: model.translate(kind.listTitle),
            count: model.openCount(kind),
            selected: model.filter.kind == kind
        ) {
            withAnimation(.easeOut(duration: 0.2)) { model.filter.kind = kind }
        }
    }
}

extension WorkItemKind {
    var listTitle: String { self == .pullRequest ? "Pull Requests" : "Issues" }
}
