import SwiftUI
import AppKit

// MARK: - Palette (Tailwind zinc / emerald / rose / amber / sky, matching the React mock)

public extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

public extension Color {
    init(hex: UInt32, alpha: CGFloat = 1) { self.init(nsColor: NSColor(hex: hex, alpha: alpha)) }

    /// Appearance-aware colour, resolved by the window's effective appearance (driven by `preferredColorScheme`).
    init(light: NSColor, dark: NSColor) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

public enum Zinc {
    public static let c50: UInt32 = 0xFAFAFA, c100: UInt32 = 0xF4F4F5, c200: UInt32 = 0xE4E4E7, c300: UInt32 = 0xD4D4D8
    public static let c400: UInt32 = 0xA1A1AA, c500: UInt32 = 0x71717A, c600: UInt32 = 0x52525B, c700: UInt32 = 0x3F3F46
    public static let c800: UInt32 = 0x27272A, c900: UInt32 = 0x18181B, c950: UInt32 = 0x09090B
}

public enum Palette {
    private static func dyn(_ l: UInt32, _ d: UInt32, la: CGFloat = 1, da: CGFloat = 1) -> Color {
        Color(light: NSColor(hex: l, alpha: la), dark: NSColor(hex: d, alpha: da))
    }

    public static let appBackground = dyn(Zinc.c50, Zinc.c950)
    public static let surface = dyn(0xFFFFFF, Zinc.c950)
    public static let surfaceRaised = dyn(0xFFFFFF, Zinc.c900)
    public static let surfaceMuted = dyn(Zinc.c50, Zinc.c900, da: 0.6)
    public static let subtle = dyn(Zinc.c100, Zinc.c900)
    public static let sidebar = dyn(Zinc.c50, Zinc.c950, la: 0.7)
    public static let selection = dyn(Zinc.c200, Zinc.c800, la: 0.7)
    public static let hover = dyn(Zinc.c100, Zinc.c900)
    public static let border = dyn(Zinc.c200, Zinc.c800)
    public static let borderStrong = dyn(Zinc.c300, Zinc.c700)
    public static let borderFaint = dyn(Zinc.c100, Zinc.c800, da: 0.8)

    public static let text = dyn(Zinc.c950, Zinc.c50)
    public static let textStrong = dyn(Zinc.c900, Zinc.c100)
    public static let textSecondary = dyn(Zinc.c700, Zinc.c300)
    public static let textMuted = dyn(Zinc.c500, Zinc.c400)
    public static let textFaint = dyn(Zinc.c400, Zinc.c500)

    public static let primary = dyn(Zinc.c900, Zinc.c100)
    public static let primaryHover = dyn(Zinc.c800, Zinc.c200)
    public static let onPrimary = dyn(Zinc.c50, Zinc.c950)

    public static let success = dyn(0x059669, 0x34D399)
    public static let danger = dyn(0xE11D48, 0xFB7185)
    public static let warning = dyn(0xD97706, 0xFBBF24)
    public static let successBg = dyn(0xECFDF5, 0x022C22, da: 0.4)
    public static let successBorder = dyn(0xA7F3D0, 0x064E3B, da: 0.6)
    public static let successText = dyn(0x047857, 0x34D399)
    public static let warningBg = dyn(0xFFFBEB, 0x451A03, da: 0.4)
    public static let warningBorder = dyn(0xFDE68A, 0x78350F, da: 0.7)
    public static let warningText = dyn(0xB45309, 0xFBBF24)
    public static let dangerBg = dyn(0xFFF1F2, 0x4C0519, da: 0.5)
    public static let dangerBorder = dyn(0xFECDD3, 0x881337)
    public static let diffAddBg = dyn(0xECFDF5, 0x022C22, da: 0.4)
    public static let diffAddText = dyn(0x022C22, 0xA7F3D0)
    public static let diffDelBg = dyn(0xFFF1F2, 0x4C0519, da: 0.4)
    public static let diffDelText = dyn(0x4C0519, 0xFECDD3)

    public static let amberDot = Color(hex: 0xF59E0B)
    public static let roseDot = Color(hex: 0xF43F5E)
    public static let emeraldDot = Color(hex: 0x10B981)
    public static let zincDot = Color(hex: Zinc.c400)
}

/// Fixed (always-dark) colours for the embedded terminal.
public enum Term {
    public static let bg = Color(hex: Zinc.c950)
    public static let bar = Color(hex: Zinc.c900, alpha: 0.95)
    public static let border = Color(hex: Zinc.c800)
    public static let chip = Color(hex: Zinc.c800)
    public static let text = Color(hex: Zinc.c300)
    public static let bright = Color(hex: Zinc.c100)
    public static let dim = Color(hex: Zinc.c500)
    public static let faint = Color(hex: Zinc.c600)
    public static let success = Color(hex: 0x34D399)
    public static let warn = Color(hex: 0xFBBF24)
    public static let error = Color(hex: 0xFB7185)
    public static let prompt = Color(hex: 0xFDA4AF)
    public static let accent = Color(hex: 0x7DD3FC)
    public static let addText = Color(hex: 0x6EE7B7), addBg = Color(hex: 0x022C22, alpha: 0.5)
    public static let delText = Color(hex: 0xFDA4AF), delBg = Color(hex: 0x4C0519, alpha: 0.5)
}

// MARK: - Typography helpers

public extension Font {
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

public struct SectionLabel: View {
    let text: String
    var icon: String?
    var size: CGFloat = 10

    public init(text: String, icon: String? = nil, size: CGFloat = 10) {
        self.text = text
        self.icon = icon
        self.size = size
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.ui(size + 1)) }
            Text(text.uppercased()).font(.ui(size, .semibold)).tracking(0.6)
        }
        .foregroundStyle(Palette.textMuted)
    }
}

// MARK: - Buttons

public enum ButtonSize {
    case small, regular
    public var height: CGFloat { self == .small ? 28 : 32 }
    public var font: Font { self == .small ? .ui(11, .medium) : .ui(12, .medium) }
    public var hPadding: CGFloat { self == .small ? 10 : 13 }
}

public struct PrimaryButtonStyle: ButtonStyle {
    public var size: ButtonSize
    public var destructive: Bool
    /// Plays an animation on the `Label` icon each time the pointer enters the button.
    public var iconAnimation: HoverIconAnimation?

    public init(size: ButtonSize = .regular, destructive: Bool = false, iconAnimation: HoverIconAnimation? = nil) {
        self.size = size
        self.destructive = destructive
        self.iconAnimation = iconAnimation
    }

    public func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, enabled in
            Group {
                if let iconAnimation {
                    configuration.label.labelStyle(AnimatedIconLabelStyle(animation: iconAnimation, hovering: hovering))
                } else {
                    configuration.label
                }
            }
                .font(size.font)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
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
public enum HoverIconAnimation {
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

public struct SecondaryButtonStyle: ButtonStyle {
    public var size: ButtonSize
    public var filled: Bool

    public init(size: ButtonSize = .regular, filled: Bool = false) {
        self.size = size
        self.filled = filled
    }

    public func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, enabled in
            configuration.label
                .font(size.font)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, size.hPadding)
                .frame(height: size.height)
                .foregroundStyle(Palette.textSecondary)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Palette.hover : (filled ? Palette.subtle : Palette.surface)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(filled ? Palette.borderStrong : Palette.border))
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

public struct IconButtonStyle: ButtonStyle {
    public var bordered: Bool

    public init(bordered: Bool = false) {
        self.bordered = bordered
    }

    public func makeBody(configuration: Configuration) -> some View {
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
public struct RowButtonStyle: ButtonStyle {
    public var selected: Bool
    public var cornerRadius: CGFloat

    public init(selected: Bool = false, cornerRadius: CGFloat = 6) {
        self.selected = selected
        self.cornerRadius = cornerRadius
    }

    public func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration, pressScale: 0.99) { hovering, _ in
            configuration.label
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: cornerRadius).fill(selected ? Palette.selection : (hovering ? Palette.hover : .clear)))
        }
    }
}

/// One of several choices shown side by side.
public struct ChoiceButtonStyle: ButtonStyle {
    let active: Bool

    public init(active: Bool) {
        self.active = active
    }

    public func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration) { hovering, _ in
            configuration.label
                .font(.ui(12, .medium))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .foregroundStyle(active ? Palette.onPrimary : Palette.textSecondary)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Palette.primary : (hovering ? Palette.hover : Palette.surface)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? Palette.primary : Palette.border))
        }
    }
}

/// A sidebar entry with an icon and a count.
public struct SidebarRow: View {
    let icon: String
    let title: String
    let count: Int
    let selected: Bool
    let action: () -> Void

    public init(icon: String, title: String, count: Int, selected: Bool, action: @escaping () -> Void) {
        self.icon = icon
        self.title = title
        self.count = count
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.ui(11)).frame(width: 14)
                Text(title).font(.ui(12, .medium)).lineLimit(1)
                Spacer()
                Text("\(count)").font(.mono(11)).foregroundStyle(Palette.textMuted).contentTransition(.numericText())
            }
            .foregroundStyle(selected ? Palette.text : Palette.textMuted)
            .padding(.horizontal, 10)
            .frame(height: 28)
        }
        .buttonStyle(RowButtonStyle(selected: selected))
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

public struct PillOption<Value: Hashable> {
    public let value: Value
    public let label: String
    public var icon: String?

    public init(_ value: Value, _ label: String, icon: String? = nil) {
        self.value = value
        self.label = label
        self.icon = icon
    }
}

public struct PillSegment<Value: Hashable>: View {
    let options: [PillOption<Value>]
    @Binding var selection: Value
    var fill: Bool
    var fontSize: CGFloat
    @Namespace private var ns

    public init(options: [PillOption<Value>], selection: Binding<Value>, fill: Bool = false, fontSize: CGFloat = 11) {
        self.options = options
        self._selection = selection
        self.fill = fill
        self.fontSize = fontSize
    }

    public var body: some View {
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

public extension View {
    func fieldStyle(mono: Bool = false, height: CGFloat? = 32, invalid: Bool = false, readOnly: Bool = false) -> some View {
        modifier(FieldBackground(mono: mono, height: height, invalid: invalid, readOnly: readOnly))
    }

    func card(radius: CGFloat = 8, fill: Color = Palette.surface) -> some View {
        background(RoundedRectangle(cornerRadius: radius).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Palette.border))
            .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

public struct SearchField: View {
    let placeholder: String
    @Binding var text: String

    public init(placeholder: String, text: Binding<String>) {
        self.placeholder = placeholder
        self._text = text
    }

    public var body: some View {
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

public struct PromptEditor: View {
    @Binding var text: String
    var placeholder: String
    var minHeight: CGFloat
    var fill: Color
    var mono: Bool

    public init(text: Binding<String>, placeholder: String = "", minHeight: CGFloat = 80, fill: Color = Palette.surfaceMuted, mono: Bool = true) {
        self._text = text
        self.placeholder = placeholder
        self.minHeight = minHeight
        self.fill = fill
        self.mono = mono
    }

    public var body: some View {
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

public struct Badge: View {
    public enum Variant { case outline, secondary, solid }
    let text: String
    var variant: Variant
    var mono: Bool
    var size: CGFloat

    public init(text: String, variant: Variant = .outline, mono: Bool = false, size: CGFloat = 11) {
        self.text = text
        self.variant = variant
        self.mono = mono
        self.size = size
    }

    public var body: some View {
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

public struct Avatar: View {
    let initials: String
    var large: Bool

    public init(initials: String, large: Bool = false) {
        self.initials = initials
        self.large = large
    }

    public var body: some View {
        let d: CGFloat = large ? 28 : 20
        Text(initials)
            .font(.ui(large ? 11 : 9, .semibold))
            .foregroundStyle(Palette.textSecondary)
            .frame(width: d, height: d)
            .background(Circle().fill(Palette.subtle))
            .overlay(Circle().strokeBorder(Palette.borderStrong.opacity(0.7)))
    }
}

public struct PulseModifier: ViewModifier {
    let active: Bool
    @State private var on = false

    public init(active: Bool) {
        self.active = active
    }

    public func body(content: Content) -> some View {
        content
            .opacity(active && on ? 0.45 : 1)
            .onAppear {
                guard active else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

public struct BranchFlow: View {
    let source: String
    let target: String
    var size: CGFloat

    public init(source: String, target: String, size: CGFloat = 10) {
        self.source = source
        self.target = target
        self.size = size
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.triangle.branch").font(.ui(size))
            Text(source).lineLimit(1).truncationMode(.middle)
            Image(systemName: "arrow.right").font(.ui(size - 2))
            Text(target).lineLimit(1)
        }
        .font(.mono(size))
    }
}

public struct CountPill: View {
    let count: Int

    public init(count: Int) {
        self.count = count
    }

    public var body: some View {
        Text("\(count)")
            .font(.ui(10, .medium))
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(Palette.subtle))
            .contentTransition(.numericText())
    }
}

/// Wrapping horizontal layout for label chips / preset buttons.
public struct FlowLayout: Layout {
    public var spacing: CGFloat

    public init(spacing: CGFloat = 6) {
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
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

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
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
public struct RiseIn: ViewModifier {
    var delay: Double
    @State private var shown = false

    public init(delay: Double = 0) {
        self.delay = delay
    }

    public func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 6)
            .onAppear { withAnimation(.easeOut(duration: 0.25).delay(delay)) { shown = true } }
    }
}

public extension View {
    func riseIn(delay: Double = 0) -> some View { modifier(RiseIn(delay: delay)) }
}
