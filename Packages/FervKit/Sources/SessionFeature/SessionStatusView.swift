import DesignSystem
import Domain
import SwiftUI

extension SessionStatus {
    /// English source string, translated by the UI.
    var title: String {
        switch self {
        case .unknown: return "Status unknown"
        case .running: return "Running"
        case .waitingForApproval: return "Awaiting approval"
        case .waitingForAnswer: return "Awaiting an answer"
        case .ready: return "Ready for input"
        case .completed: return "Completed"
        case .stopped: return "Stopped"
        }
    }
}

extension WorkItemState {
    /// English source string for an item that is not open, translated by the UI.
    func closedTitle(for kind: WorkItemKind) -> String {
        if self == .merged { return "Pull request is merged" }
        return kind == .pullRequest ? "Pull request is closed" : "Issue is closed"
    }
}

/// A coloured dot for the state of a Session.
struct SessionStatusDot: View {
    let status: SessionStatus

    var body: some View {
        Group {
            switch status {
            case .unknown: Circle().strokeBorder(Palette.textMuted, style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
            case .running: Circle().fill(Palette.amberDot).modifier(PulseModifier(active: true))
            case .waitingForApproval, .waitingForAnswer: Circle().fill(Palette.roseDot).modifier(PulseModifier(active: true))
            case .ready: Circle().strokeBorder(Palette.emeraldDot, lineWidth: 1.5)
            case .completed: Circle().fill(Palette.emeraldDot)
            case .stopped: Circle().fill(Palette.zincDot)
            }
        }
        .frame(width: 8, height: 8)
        .id(status)
    }
}

/// The state of an item's Session, for lists and tabs. Empty when there is none.
public struct SessionStatusLabel: View {
    @Environment(SessionModel.self) private var model
    private let item: WorkItemID

    public init(item: WorkItemID) {
        self.item = item
    }

    public var body: some View {
        if let status = model.status(of: item) {
            HStack(spacing: 5) {
                SessionStatusDot(status: status)
                // Both kinds of waiting need the user, but for different reasons.
                if status == .waitingForApproval || status == .waitingForAnswer {
                    Text(model.translate(status.title)).font(.ui(10, .medium)).foregroundStyle(Palette.danger).lineLimit(1)
                }
            }
            .help(model.translate(status.title))
        } else if model.drafts[item] != nil {
            Circle().strokeBorder(Palette.textMuted, lineWidth: 1).frame(width: 8, height: 8)
                .help(model.translate("Draft prompt ready"))
        }
    }
}

/// The running Sessions of every repository.
public struct SessionSidebarSection: View {
    @Environment(SessionModel.self) private var model
    private let selected: WorkItemID?
    private let open: (LiveSession) -> Void

    public init(selected: WorkItemID?, open: @escaping (LiveSession) -> Void) {
        self.selected = selected
        self.open = open
    }

    public var body: some View {
        let sessions = model.liveSessions
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack {
                SectionLabel(text: model.translate("Active Sessions"), icon: "terminal")
                Spacer()
                Text(verbatim: "\(sessions.count)").font(.mono(10)).foregroundStyle(Palette.textFaint)
            }
            .padding(.horizontal, 10).padding(.top, 4)

            ForEach(sessions) { session in
                Button { open(session) } label: { row(session) }
                    .buttonStyle(RowButtonStyle(selected: selected == session.itemID))
                    .contextMenu {
                        Button(model.translate("Open session")) { open(session) }
                        Button(model.translate("End session")) { Task { await session.end() } }
                            .disabled(session.isEnding)
                    }
            }
        }
    }

    private func row(_ session: LiveSession) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                SessionStatusDot(status: session.status)
                Text(verbatim: "#\(session.itemID.number)").font(.mono(12, .medium)).foregroundStyle(Palette.textStrong)
                if !session.itemState.isOpen {
                    Text(model.translate(session.itemState == .merged ? "Merged" : "Closed"))
                        .font(.ui(10, .medium)).foregroundStyle(Palette.textMuted).lineLimit(1)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.surfaceMuted))
                }
                Spacer()
                Text(model.translate(session.status.title)).font(.ui(10)).foregroundStyle(Palette.textMuted).lineLimit(1)
            }
            Text(verbatim: "\(session.itemID.repository) · \(session.worktree.branch)")
                .font(.mono(10)).foregroundStyle(Palette.textMuted).lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
    }
}
