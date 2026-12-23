import DesignSystem
import Domain
import SwiftUI

/// The terminal of a Session with its status and approval buttons.
struct TerminalPane: View {
    @Environment(SessionModel.self) private var model
    let session: LiveSession
    let itemState: WorkItemState

    var body: some View {
        VStack(spacing: 0) {
            statusBar
            if session.isLive, session.endsWhenIdle || session.continuesOnClosedItem { closedBar }
            TerminalScreenView(screen: session.screen)
                .id(session.id)
                .padding(8)
            if session.status == .waitingForApproval { approvalBar }
            if session.status == .stopped { stoppedBar }
        }
        .background(Term.bg)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Term.border))
        .environment(\.colorScheme, .dark)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Label("\(session.profile.name) · \(session.profile.model)", systemImage: "terminal")
                .fontWeight(.semibold)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(Term.bright)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(Term.chip))
            Label(session.worktree.branch, systemImage: "arrow.triangle.branch")
                .foregroundStyle(Term.text).lineLimit(1).truncationMode(.middle)
                .help(session.worktree.path)
            Spacer()
            HStack(spacing: 6) {
                SessionStatusDot(status: session.status)
                Text(model.translate(session.status.title))
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(Term.text)
            // The bar below has the button when it asks the user to end the Session.
            if session.isLive, !session.continuesOnClosedItem { endButton }
        }
        .font(.mono(11))
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Term.bar)
        .overlay(alignment: .bottom) { Rectangle().fill(Term.border).frame(height: 1) }
    }

    private var endButton: some View {
        Button(model.translate("End session")) { Task { await session.end() } }
            .buttonStyle(TerminalButtonStyle())
            .disabled(session.isEnding)
    }

    private var closedBar: some View {
        HStack(spacing: 8) {
            Text(model.translate(session.itemState.closedTitle(for: session.kind))).fontWeight(.semibold).foregroundStyle(Term.bright)
            Text(model.translate(closedHint)).foregroundStyle(Term.text)
            Spacer()
            if session.continuesOnClosedItem { endButton }
        }
        .font(.mono(11))
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Term.bar)
        .overlay(alignment: .bottom) { Rectangle().fill(Term.border).frame(height: 1) }
    }

    private var closedHint: String {
        if session.continuesOnClosedItem { return "This session does not end on its own. End it when you are done." }
        return session.status == .running || !session.isBusy
            ? "The session ends when the agent has finished."
            : "Respond to the agent, or end the session."
    }

    private var approvalBar: some View {
        HStack {
            Text(model.translate(
                session.canApprove || !session.canDeny
                    ? "Command awaiting confirmation"
                    : "The selection in the terminal may have moved. Approve there."
            ))
            .font(.mono(11)).foregroundStyle(Term.prompt)
            Spacer()
            Button(model.translate("Approve")) { session.answer(.approve) }
                .buttonStyle(TerminalButtonStyle(prominent: true))
                .disabled(!session.canApprove)
            Button(model.translate("Deny")) { session.answer(.deny) }
                .buttonStyle(TerminalButtonStyle())
                .disabled(!session.canDeny)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Term.delBg)
        .overlay(alignment: .top) { Rectangle().fill(Term.border).frame(height: 1) }
    }

    private var stoppedBar: some View {
        HStack(spacing: 10) {
            Image(systemName: session.failed ? "exclamationmark.triangle.fill" : "stop.circle")
            Text(model.launchFailures[session.itemID] ?? stoppedReason)
            Spacer()
            ResumeButton(item: session.itemID, itemState: itemState)
        }
        .font(.mono(11))
        .foregroundStyle(session.failed ? Term.error : Term.text)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Term.bar)
        .overlay(alignment: .top) { Rectangle().fill(Term.border).frame(height: 1) }
    }

    private var stoppedReason: String {
        if session.endedWithItem { return model.translate("Session ended because its issue or pull request was closed.") }
        guard session.failed, let exit = session.exit else { return model.translate("Session ended.") }
        switch exit {
        case .code(127), .code(126):
            return model.translate("The CLI could not be started. See the message above.")
        case .code(let code):
            return model.translate("The CLI ended with an error (exit code {{code}}). See the output above.", ["code": code])
        case .signal(let signal):
            return model.translate("The CLI was ended by the system (signal {{signal}}).", ["signal": signal])
        }
    }
}

/// Continues a stopped Session's conversation.
struct ResumeButton: View {
    @Environment(SessionModel.self) private var model
    let item: WorkItemID
    let itemState: WorkItemState

    var body: some View {
        Button { Task { await model.resume(item, itemState: itemState) } } label: {
            HStack(spacing: 5) {
                if model.launching.contains(item) { ProgressView().controlSize(.mini) }
                Text(model.translate("Resume conversation"))
            }
        }
        .buttonStyle(TerminalButtonStyle(prominent: true))
        .disabled(model.launching.contains(item))
    }
}

/// A Session from an earlier run of Ferv. Its terminal is gone, but the conversation can continue.
struct StoppedSessionView: View {
    @Environment(SessionModel.self) private var model
    let record: SessionRecord
    let itemState: WorkItemState

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                SessionStatusDot(status: .stopped)
                Text(model.translate("Stopped")).font(.ui(13, .medium)).foregroundStyle(Term.bright)
            }
            VStack(spacing: 4) {
                Text(verbatim: "\(record.profile.name) · \(record.profile.model)")
                Label(record.worktree.branch, systemImage: "arrow.triangle.branch")
            }
            .font(.mono(11)).foregroundStyle(Term.text)
            ResumeButton(item: record.itemID, itemState: itemState)
            if let failure = model.launchFailures[record.itemID] {
                Text(failure).font(.ui(12)).foregroundStyle(Term.error).multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Term.bg)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .environment(\.colorScheme, .dark)
    }
}

struct TerminalButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.mono(11, .medium))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(prominent ? Term.bg : Term.bright)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 4).fill(prominent ? Term.success : Term.chip))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}
