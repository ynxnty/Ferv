import DesignSystem
import Domain
import SwiftUI

struct OverviewTab: View {
    @Environment(WorkItemModel.self) private var model
    let item: WorkItemDetail

    /// Below this width, the metadata moves under the text instead of squeezing it.
    private static let twoColumnWidth: CGFloat = 680

    var body: some View {
        GeometryReader { geometry in
            if geometry.size.width >= Self.twoColumnWidth {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { conversation.padding(24) }
                    Divider()
                    ScrollView { MetadataSidebar(item: item).padding(20) }
                        .scrollIndicators(.never)
                        .frame(width: 250)
                        .background(Palette.surfaceMuted.opacity(0.5))
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        conversation
                        Divider()
                        MetadataSidebar(item: item)
                    }
                    .padding(20)
                }
            }
        }
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 20) {
            description
            if !item.checks.isEmpty { ChecksCard(item: item) }
            if !item.comments.isEmpty { activity }
            if let failure = model.changeFailures[item.id] {
                Label(failure, systemImage: "exclamationmark.triangle").font(.ui(12)).foregroundStyle(Palette.danger)
                    .textSelection(.enabled)
            }
            CommentComposer(item: item.id)
        }
    }

    private var description: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Avatar(initials: WorkItemPerson(login: item.author).initials)
                Text(item.author).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                Text(model.translate("commented {{time}}", ["time": model.relativeTime(item.createdAt)]))
                    .font(.ui(12)).foregroundStyle(Palette.textMuted)
                Spacer()
                Badge(text: model.translate("Author")).fixedSize()
            }
            .lineLimit(1)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Palette.surfaceMuted)
            Divider()
            Group {
                if item.body.isEmpty {
                    Text(model.translate("No description provided.")).italic()
                        .font(.ui(12)).foregroundStyle(Palette.textFaint)
                } else {
                    MarkdownView(item.body) { task, done in
                        Task { await model.setTask(task, done: done, in: item.id) }
                    }
                    .disabled(!model.canChange(item.id))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel(text: model.translate("Activity"), size: 11)
            ForEach(item.comments) { comment in
                HStack(alignment: .top, spacing: 12) {
                    Avatar(initials: WorkItemPerson(login: comment.author).initials).padding(.top, 6)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(comment.author).font(.ui(12, .semibold)).foregroundStyle(Palette.textStrong)
                            if comment.author == item.author { Badge(text: model.translate("Author"), variant: .secondary) }
                            Text(model.relativeTime(comment.createdAt)).font(.ui(12)).foregroundStyle(Palette.textFaint)
                        }
                        if let location = comment.location {
                            Label(location, systemImage: "text.alignleft").font(.mono(11)).foregroundStyle(Palette.textMuted)
                        }
                        MarkdownView(comment.body, size: 12)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
            }
        }
    }
}

private struct ChecksCard: View {
    @Environment(WorkItemModel.self) private var model
    let item: WorkItemDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                CIIcon(status: item.ciStatus)
                Text(model.translate("CI — {{summary}}", ["summary": model.translate(item.ciStatus.title)]))
                    .font(.ui(12, .medium)).foregroundStyle(Palette.textStrong)
            }
            ForEach(Array(item.checks.enumerated()), id: \.offset) { _, check in
                HStack(spacing: 8) {
                    CIIcon(status: check.status)
                    if let url = check.url.flatMap(URL.init(string:)) {
                        Link(check.name, destination: url)
                    } else {
                        Text(check.name)
                    }
                    Spacer()
                    Text(model.translate(check.status.title)).foregroundStyle(Palette.textMuted)
                }
                .font(.ui(11))
                .foregroundStyle(Palette.textSecondary)
                .padding(.leading, 20)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .card(fill: Palette.surfaceMuted)
    }
}

struct CIIcon: View {
    let status: WorkItemCIStatus

    var body: some View {
        switch status {
        case .none: EmptyView()
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.danger)
        case .running: Image(systemName: "clock").foregroundStyle(Palette.warning)
        }
    }
}

extension WorkItemCIStatus {
    var title: String {
        switch self {
        case .none: return "None"
        case .passed: return "Passed"
        case .failed: return "Failed"
        case .running: return "Running"
        }
    }
}

struct MetadataSidebar: View {
    @Environment(WorkItemModel.self) private var model
    @Environment(\.workItemSlots) private var slots
    let item: WorkItemDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            slots.metadata(item)
            block(first: true) {
                SectionLabel(text: model.translate("Assignees"), size: 11)
                let agent = slots.assignedAgent(item.id)
                if let agent { agent }
                if item.assignees.isEmpty, agent == nil { empty("Unassigned") }
                ForEach(item.assignees, id: \.self) { person in
                    HStack(spacing: 8) {
                        Avatar(initials: person.initials)
                        Text(person.login).font(.ui(12)).foregroundStyle(Palette.textStrong)
                    }
                }
            }
            if item.kind == .pullRequest {
                block {
                    SectionLabel(text: model.translate("Reviewers"), icon: "person.2", size: 11)
                    if item.reviewers.isEmpty { empty("No reviewers") }
                    ForEach(item.reviewers) { reviewer in
                        HStack(spacing: 8) {
                            Avatar(initials: WorkItemPerson(login: reviewer.login).initials)
                            Text(reviewer.login).foregroundStyle(Palette.textStrong)
                            Spacer()
                            verdict(reviewer.verdict)
                        }
                        .font(.ui(12))
                    }
                }
            }
            block {
                SectionLabel(text: model.translate("Labels"), icon: "tag", size: 11)
                if item.labels.isEmpty { empty("None") }
                FlowLayout(spacing: 6) { ForEach(item.labels, id: \.self) { Badge(text: $0.name) } }
            }
            block {
                SectionLabel(text: model.translate("Milestone"), icon: "flag", size: 11)
                if let milestone = item.milestone {
                    Text(milestone).font(.ui(12, .medium)).foregroundStyle(Palette.textStrong)
                } else {
                    empty("None")
                }
            }
            block {
                SectionLabel(
                    text: model.translate(item.kind == .issue ? "Linked Pull Requests" : "Linked Issues"), icon: "link", size: 11
                )
                if item.linkedItems.isEmpty { empty("None") }
                ForEach(item.linkedItems) { linked in
                    Button {
                        Task { await model.openLinkedItem(linked) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(linked.repository == item.id.repository ? linked.displayText : linked.repository + linked.displayText)
                                .font(.mono(11)).foregroundStyle(Palette.textMuted)
                            if let title = linked.title {
                                Text(title).font(.ui(12)).foregroundStyle(Palette.textStrong).lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(model.translate(text)).font(.ui(12)).foregroundStyle(Palette.textFaint)
    }

    private func verdict(_ verdict: WorkItemReviewVerdict) -> some View {
        Group {
            switch verdict {
            case .approved: Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success).help(model.translate("Approved"))
            case .changesRequested: Image(systemName: "exclamationmark.circle").foregroundStyle(Palette.warning).help(model.translate("Changes Requested"))
            case .commented: Image(systemName: "bubble.left").foregroundStyle(Palette.textFaint).help(model.translate("Commented"))
            case .pending: Image(systemName: "clock").foregroundStyle(Palette.textFaint).help(model.translate("Awaiting review"))
            }
        }
    }

    private func block<Content: View>(first: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, first ? 0 : 12)
            .padding(.bottom, 16)
            .overlay(alignment: .top) { if !first { Rectangle().fill(Palette.border).frame(height: 1) } }
    }
}
