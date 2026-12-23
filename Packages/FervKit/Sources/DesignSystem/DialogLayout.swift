import SwiftUI

/// The shared layout of confirmation dialogs: icon, title, message, details, and buttons.
public struct DialogLayout<Details: View, Actions: View>: View {
    public enum Tone { case neutral, warning, danger }

    let icon: String
    let tone: Tone
    let title: String
    let message: String
    let details: Details
    let actions: Actions

    public init(
        icon: String, tone: Tone, title: String, message: String,
        @ViewBuilder details: () -> Details, @ViewBuilder actions: () -> Actions
    ) {
        self.icon = icon
        self.tone = tone
        self.title = title
        self.message = message
        self.details = details()
        self.actions = actions()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon).font(.ui(13)).foregroundStyle(colors.foreground)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(colors.background))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(colors.border))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.ui(14, .semibold)).foregroundStyle(Palette.text)
                    Text(message).font(.ui(12)).foregroundStyle(Palette.textMuted).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            details
            HStack(spacing: 8) {
                Spacer()
                actions
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(Palette.surface)
    }

    private var colors: (background: Color, border: Color, foreground: Color) {
        switch tone {
        case .neutral: return (Palette.subtle, Palette.border, Palette.textSecondary)
        case .warning: return (Palette.warningBg, Palette.warningBorder, Palette.warning)
        case .danger: return (Palette.dangerBg, Palette.dangerBorder, Palette.danger)
        }
    }
}

/// A text button that turns red under the pointer.
public struct DangerLinkStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, _ in
            configuration.label.foregroundStyle(hovering ? Palette.danger : Palette.textMuted)
        }
    }
}
