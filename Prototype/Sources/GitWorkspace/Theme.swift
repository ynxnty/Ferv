import SwiftUI
import AppKit

// MARK: - Palette (Tailwind zinc / emerald / rose / amber / sky, matching the React mock)

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32, alpha: CGFloat = 1) { self.init(nsColor: NSColor(hex: hex, alpha: alpha)) }

    /// Appearance-aware colour, resolved by the window's effective appearance (driven by `preferredColorScheme`).
    init(light: NSColor, dark: NSColor) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

enum Zinc {
    static let c50: UInt32 = 0xFAFAFA, c100: UInt32 = 0xF4F4F5, c200: UInt32 = 0xE4E4E7, c300: UInt32 = 0xD4D4D8
    static let c400: UInt32 = 0xA1A1AA, c500: UInt32 = 0x71717A, c600: UInt32 = 0x52525B, c700: UInt32 = 0x3F3F46
    static let c800: UInt32 = 0x27272A, c900: UInt32 = 0x18181B, c950: UInt32 = 0x09090B
}

enum Palette {
    private static func dyn(_ l: UInt32, _ d: UInt32, la: CGFloat = 1, da: CGFloat = 1) -> Color {
        Color(light: NSColor(hex: l, alpha: la), dark: NSColor(hex: d, alpha: da))
    }

    static let appBackground = dyn(Zinc.c50, Zinc.c950)
    static let surface = dyn(0xFFFFFF, Zinc.c950)
    static let surfaceRaised = dyn(0xFFFFFF, Zinc.c900)
    static let surfaceMuted = dyn(Zinc.c50, Zinc.c900, da: 0.6)
    static let subtle = dyn(Zinc.c100, Zinc.c900)
    static let sidebar = dyn(Zinc.c50, Zinc.c950, la: 0.7)
    static let selection = dyn(Zinc.c200, Zinc.c800, la: 0.7)
    static let hover = dyn(Zinc.c100, Zinc.c900)
    static let border = dyn(Zinc.c200, Zinc.c800)
    static let borderStrong = dyn(Zinc.c300, Zinc.c700)
    static let borderFaint = dyn(Zinc.c100, Zinc.c800, da: 0.8)

    static let text = dyn(Zinc.c950, Zinc.c50)
    static let textStrong = dyn(Zinc.c900, Zinc.c100)
    static let textSecondary = dyn(Zinc.c700, Zinc.c300)
    static let textMuted = dyn(Zinc.c500, Zinc.c400)
    static let textFaint = dyn(Zinc.c400, Zinc.c500)

    static let primary = dyn(Zinc.c900, Zinc.c100)
    static let primaryHover = dyn(Zinc.c800, Zinc.c200)
    static let onPrimary = dyn(Zinc.c50, Zinc.c950)

    static let success = dyn(0x059669, 0x34D399)
    static let danger = dyn(0xE11D48, 0xFB7185)
    static let warning = dyn(0xD97706, 0xFBBF24)
    static let successBg = dyn(0xECFDF5, 0x022C22, da: 0.4)
    static let successBorder = dyn(0xA7F3D0, 0x064E3B, da: 0.6)
    static let successText = dyn(0x047857, 0x34D399)
    static let warningBg = dyn(0xFFFBEB, 0x451A03, da: 0.4)
    static let warningBorder = dyn(0xFDE68A, 0x78350F, da: 0.7)
    static let warningText = dyn(0xB45309, 0xFBBF24)
    static let dangerBg = dyn(0xFFF1F2, 0x4C0519, da: 0.5)
    static let dangerBorder = dyn(0xFECDD3, 0x881337)
    static let diffAddBg = dyn(0xECFDF5, 0x022C22, da: 0.4)
    static let diffAddText = dyn(0x022C22, 0xA7F3D0)
    static let diffDelBg = dyn(0xFFF1F2, 0x4C0519, da: 0.4)
    static let diffDelText = dyn(0x4C0519, 0xFECDD3)

    static let amberDot = Color(hex: 0xF59E0B)
    static let roseDot = Color(hex: 0xF43F5E)
    static let emeraldDot = Color(hex: 0x10B981)
    static let zincDot = Color(hex: Zinc.c400)
}

/// Fixed (always-dark) colours for the embedded terminal.
enum Term {
    static let bg = Color(hex: Zinc.c950)
    static let bar = Color(hex: Zinc.c900, alpha: 0.95)
    static let border = Color(hex: Zinc.c800)
    static let chip = Color(hex: Zinc.c800)
    static let text = Color(hex: Zinc.c300)
    static let bright = Color(hex: Zinc.c100)
    static let dim = Color(hex: Zinc.c500)
    static let faint = Color(hex: Zinc.c600)
    static let success = Color(hex: 0x34D399)
    static let warn = Color(hex: 0xFBBF24)
    static let error = Color(hex: 0xFB7185)
    static let prompt = Color(hex: 0xFDA4AF)
    static let accent = Color(hex: 0x7DD3FC)
    static let addText = Color(hex: 0x6EE7B7), addBg = Color(hex: 0x022C22, alpha: 0.5)
    static let delText = Color(hex: 0xFDA4AF), delBg = Color(hex: 0x4C0519, alpha: 0.5)
}

// MARK: - Typography helpers

extension Font {
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

struct SectionLabel: View {
    let text: String
    var icon: String?
    var size: CGFloat = 10
    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.ui(size + 1)) }
            Text(text.uppercased()).font(.ui(size, .semibold)).tracking(0.6)
        }
        .foregroundStyle(Palette.textMuted)
    }
}

// MARK: - Buttons

enum ButtonSize {
    case small, regular
    var height: CGFloat { self == .small ? 28 : 32 }
    var font: Font { self == .small ? .ui(11, .medium) : .ui(12, .medium) }
    var hPadding: CGFloat { self == .small ? 10 : 13 }
}

struct PrimaryButtonStyle: ButtonStyle {
    var size: ButtonSize = .regular
    var destructive = false
    /// Plays an animation on the `Label` icon each time the pointer enters the button.
    var iconAnimation: HoverIconAnimation? = nil
    func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, enabled in
            Group {
                if let iconAnimation {
                    configuration.label.labelStyle(AnimatedIconLabelStyle(animation: iconAnimation, hovering: hovering))
                } else {
                    configuration.label
                }
            }
                .font(size.font)
                .padding(.horizontal, size.hPadding)
                .frame(height: size.height)
                .foregroundStyle(destructive ? Color.white : Palette.onPrimary)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(destructive ? Color(hex: hovering ? 0xF43F5E : 0xE11D48) : (hovering ? Palette.primaryHover : Palette.primary))
                        .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                )
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

/// One-shot icon animation played when the pointer enters a button.
enum HoverIconAnimation {
    /// Quarter turn with a springy overshoot ("+" → New).
    case spin
    /// SF Symbols bounce, layer by layer (merge arrows → Merge).
    case bounce
}

struct AnimatedIconLabelStyle: LabelStyle {
    let animation: HoverIconAnimation
    let hovering: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.modifier(HoverIconEffect(animation: animation, hovering: hovering))
            configuration.title
        }
    }
}

struct HoverIconEffect: ViewModifier {
    let animation: HoverIconAnimation
    let hovering: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var plays = 0

    func body(content: Content) -> some View {
        Group {
            switch animation {
            case .spin:
                content
                    .rotationEffect(.degrees(Double(plays) * 90))
                    .animation(.spring(response: 0.45, dampingFraction: 0.5), value: plays)
            case .bounce:
                content.symbolEffect(.bounce.up.byLayer, options: .speed(1.2), value: plays)
            }
        }
        .onChange(of: hovering) { _, now in
            if now && !reduceMotion { plays += 1 }
        }
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var size: ButtonSize = .regular
    var filled = false
    func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, enabled in
            configuration.label
                .font(size.font)
                .padding(.horizontal, size.hPadding)
                .frame(height: size.height)
                .foregroundStyle(Palette.textSecondary)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Palette.hover : (filled ? Palette.subtle : Palette.surface)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(filled ? Palette.borderStrong : Palette.border))
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

struct IconButtonStyle: ButtonStyle {
    var bordered = false
    func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, enabled in
            configuration.label
                .font(.ui(13))
                .frame(width: 28, height: 28)
                .foregroundStyle(hovering ? Palette.text : Palette.textMuted)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Palette.hover : (bordered ? Palette.surface : .clear)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(bordered ? Palette.border : .clear))
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

/// Row-like button with hover background (sidebar rows, menu rows, palette rows).
struct RowButtonStyle: ButtonStyle {
    var selected = false
    var cornerRadius: CGFloat = 6
    func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration, pressScale: 0.99) { hovering, _ in
            configuration.label
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: cornerRadius).fill(selected ? Palette.selection : (hovering ? Palette.hover : .clear)))
        }
    }
}

struct StyledButton<Content: View>: View {
    let configuration: ButtonStyleConfiguration
    var pressScale: CGFloat = 0.97
    @ViewBuilder let content: (_ hovering: Bool, _ enabled: Bool) -> Content
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        content(hovering && isEnabled, isEnabled)
            .scaleEffect(configuration.isPressed ? pressScale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: hovering)
            .onHover { hovering = $0 }
    }
}

// MARK: - Segmented pills (view switcher, state filter, worktree mode)

struct PillOption<Value: Hashable> {
    let value: Value
    let label: String
    var icon: String? = nil
    init(_ value: Value, _ label: String, icon: String? = nil) { self.value = value; self.label = label; self.icon = icon }
}

struct PillSegment<Value: Hashable>: View {
    let options: [PillOption<Value>]
    @Binding var selection: Value
    var fill = false
    var fontSize: CGFloat = 11
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let active = option.value == selection
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { selection = option.value }
                } label: {
                    HStack(spacing: 5) {
                        if let icon = option.icon { Image(systemName: icon).font(.ui(fontSize)) }
                        Text(option.label).lineLimit(1)
                    }
                    .font(.ui(fontSize, .medium))
                    .foregroundStyle(active ? Palette.text : Palette.textMuted)
                    .padding(.horizontal, fill ? 6 : 10)
                    // In fill mode, never shrink a label below its natural width (avoids "Merged / Clos…").
                    .fixedSize(horizontal: fill, vertical: false)
                    .frame(maxWidth: fill ? .infinity : nil)
                    .frame(height: 24)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(light: .white, dark: NSColor(hex: Zinc.c800)))
                                .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
                                .matchedGeometryEffect(id: "pill", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 6).fill(Palette.subtle))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
    }
}

// MARK: - Fields

struct FieldBackground: ViewModifier {
    var mono = false
    var height: CGFloat? = 32
    var invalid = false
    var readOnly = false
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(mono ? .mono(12) : .ui(12))
            .foregroundStyle(readOnly ? Palette.textMuted : Palette.textStrong)
            .focused($focused)
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 6).fill(readOnly ? Palette.surfaceMuted : Palette.surfaceRaised))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(invalid ? Palette.danger : (focused ? Palette.textFaint : Palette.border), lineWidth: 1)
            )
    }
}

extension View {
    func fieldStyle(mono: Bool = false, height: CGFloat? = 32, invalid: Bool = false, readOnly: Bool = false) -> some View {
        modifier(FieldBackground(mono: mono, height: height, invalid: invalid, readOnly: readOnly))
    }

    func card(radius: CGFloat = 8, fill: Color = Palette.surface) -> some View {
        background(RoundedRectangle(cornerRadius: radius).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Palette.border))
            .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.ui(11)).foregroundStyle(Palette.textFaint)
            TextField(placeholder, text: $text).textFieldStyle(.plain).font(.ui(12))
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 6).fill(Palette.surfaceMuted))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
    }
}

struct PromptEditor: View {
    @Binding var text: String
    var placeholder = ""
    var minHeight: CGFloat = 80
    var fill: Color = Palette.surfaceMuted
    var mono = true
    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(mono ? .mono(12) : .ui(12))
                .lineSpacing(3)
                .scrollContentBackground(.hidden)
                .padding(8)
            if text.isEmpty {
                Text(placeholder).font(mono ? .mono(12) : .ui(12)).foregroundStyle(Palette.textFaint)
                    .padding(.horizontal, 13).padding(.vertical, 8).allowsHitTesting(false)
            }
        }
        .frame(minHeight: minHeight)
        .background(RoundedRectangle(cornerRadius: 6).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
    }
}

// MARK: - Primitives

struct Badge: View {
    enum Variant { case outline, secondary, solid }
    let text: String
    var variant: Variant = .outline
    var mono = false
    var size: CGFloat = 11

    var body: some View {
        Text(text)
            .font(mono ? .mono(size, .medium) : .ui(size, .medium))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(variant == .solid ? Palette.onPrimary : (variant == .secondary ? Palette.textStrong : Palette.textSecondary))
            .background(RoundedRectangle(cornerRadius: 5).fill(variant == .solid ? Palette.primary : (variant == .secondary ? Palette.subtle : .clear)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(variant == .outline ? Palette.border : .clear))
    }
}

struct Avatar: View {
    let initials: String
    var large = false
    var body: some View {
        let d: CGFloat = large ? 28 : 20
        Text(initials)
            .font(.ui(large ? 11 : 9, .semibold))
            .foregroundStyle(Palette.textSecondary)
            .frame(width: d, height: d)
            .background(Circle().fill(Palette.subtle))
            .overlay(Circle().strokeBorder(Palette.borderStrong.opacity(0.7)))
    }
}

struct PulseModifier: ViewModifier {
    let active: Bool
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .opacity(active && on ? 0.45 : 1)
            .onAppear {
                guard active else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

struct SessionStatusDot: View {
    let status: SessionStatus
    @Environment(AppStore.self) private var store

    var body: some View {
        Group {
            switch status {
            case .draft: Circle().strokeBorder(Palette.textMuted, lineWidth: 1)
            case .running: Circle().fill(Palette.amberDot).modifier(PulseModifier(active: true))
            case .waiting: Circle().fill(Palette.roseDot).modifier(PulseModifier(active: true))
            case .idle: Circle().fill(Palette.emeraldDot)
            case .stopped: Circle().fill(Palette.zincDot)
            }
        }
        .frame(width: 8, height: 8)
        .id(status)
        .help(store.t(SessionStatusDot.label(status)))
    }

    static func label(_ status: SessionStatus) -> String {
        switch status {
        case .draft: return "Draft prompt ready"
        case .running: return "Running"
        case .waiting: return "Awaiting confirmation"
        case .idle: return "Completed"
        case .stopped: return "Stopped"
        }
    }

    static func statusText(_ status: SessionStatus) -> String {
        switch status {
        case .running: return "Running"
        case .waiting: return "Awaiting confirmation"
        case .idle: return "Completed"
        case .draft: return "Draft"
        case .stopped: return "Stopped"
        }
    }
}

struct CIIcon: View {
    let status: CIStatus
    var showLabel = false
    var summary: String?
    @Environment(AppStore.self) private var store

    var body: some View {
        switch status {
        case .none: EmptyView()
        case .passed: label("checkmark.circle.fill", Palette.success, summary ?? store.t("Passed"))
        case .failed: label("xmark.circle.fill", Palette.danger, summary ?? store.t("Failed"))
        case .running: label("clock", Palette.warning, summary ?? store.t("Running")).modifier(PulseModifier(active: true))
        }
    }

    private func label(_ icon: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.ui(12))
            if showLabel { Text(text).font(.ui(11, .medium)) }
        }
        .foregroundStyle(color)
    }
}

struct ItemTypeIcon: View {
    let type: WorkType
    let state: ItemState
    var size: CGFloat = 13
    var body: some View {
        Image(systemName: type == .pr ? (state == .merged ? "arrow.triangle.merge" : "arrow.triangle.pull") : "circle.circle")
            .font(.ui(size, .medium))
            .foregroundStyle(type == .pr && state == .merged ? Palette.textFaint : Palette.textStrong)
    }
}

struct BranchFlow: View {
    let source: String
    let target: String
    var size: CGFloat = 10
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.triangle.branch").font(.ui(size))
            Text(source).lineLimit(1).truncationMode(.middle)
            Image(systemName: "arrow.right").font(.ui(size - 2))
            Text(target).lineLimit(1)
        }
        .font(.mono(size))
    }
}

struct CountPill: View {
    let count: Int
    var body: some View {
        Text("\(count)")
            .font(.ui(10, .medium))
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(Palette.subtle))
            .contentTransition(.numericText())
    }
}

/// Wrapping horizontal layout for label chips / preset buttons.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth { y += rowHeight + spacing; x = 0; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { y += rowHeight + spacing; x = bounds.minX; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Fade + rise entrance, staggered by index (replacement for the mock's animate-card-in).
struct RiseIn: ViewModifier {
    var delay: Double = 0
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 6)
            .onAppear { withAnimation(.easeOut(duration: 0.25).delay(delay)) { shown = true } }
    }
}

extension View {
    func riseIn(delay: Double = 0) -> some View { modifier(RiseIn(delay: delay)) }
}
