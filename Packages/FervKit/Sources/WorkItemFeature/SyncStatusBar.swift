import DesignSystem
import Domain
import SwiftUI

/// Shows the last sync time, failures, and a manual refresh control.
public struct SyncStatusBar: View {
    @Environment(WorkItemModel.self) private var model

    public init() {}

    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            statusIcon
            VStack(alignment: .leading, spacing: 2) {
                Text(model.syncStatusText)
                    .font(.ui(12, .medium))
                    .foregroundStyle(Palette.textStrong)
                if let reason = model.failureReason {
                    Text(reason)
                        .font(.ui(11))
                        .foregroundStyle(model.isOffline ? Palette.warningText : Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if let repository = model.activeRepository {
                Button {
                    Task { await model.sync(repository: repository, trigger: .manual) }
                } label: {
                    Label(model.translate("Refresh"), systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, isActive: model.isSyncing)
                }
                .buttonStyle(SecondaryButtonStyle(size: .small))
                .disabled(model.isSyncing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surfaceMuted)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    @ViewBuilder
    private var statusIcon: some View {
        if model.isOffline {
            Image(systemName: "wifi.slash")
                .font(.ui(12, .semibold))
                .foregroundStyle(Palette.warningText)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Palette.warningBg))
        } else if model.syncFailure != nil {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.ui(11))
                .foregroundStyle(Palette.danger)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Palette.dangerBg))
        } else if model.isSyncing {
            ProgressView()
                .controlSize(.small)
                .frame(width: 20, height: 20)
        } else {
            Image(systemName: "checkmark.circle.fill")
                .font(.ui(12))
                .foregroundStyle(Palette.success)
                .frame(width: 20, height: 20)
        }
    }
}
