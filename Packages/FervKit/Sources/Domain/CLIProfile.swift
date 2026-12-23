/// How much confirmation Devin CLI asks for before acting.
public enum PermissionMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case normal
    case acceptEdits = "accept-edits"
    case smart
    case autonomous
    case dangerous

    public var id: String { rawValue }

    /// English source string, translated by the UI.
    public var label: String {
        switch self {
        case .normal: return "Normal — ask before actions"
        case .acceptEdits: return "Accept edits"
        case .smart: return "Smart"
        case .autonomous: return "Autonomous"
        case .dangerous: return "Dangerous"
        }
    }
}

/// The agent CLI and the settings used to launch it.
public struct CLIProfile: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var binary: String
    public var model: String
    public var argsTemplate: String
    public var permissionMode: PermissionMode
    public var enabled: Bool

    public init(
        id: String,
        name: String,
        binary: String,
        model: String,
        argsTemplate: String,
        permissionMode: PermissionMode,
        enabled: Bool
    ) {
        self.id = id
        self.name = name
        self.binary = binary
        self.model = model
        self.argsTemplate = argsTemplate
        self.permissionMode = permissionMode
        self.enabled = enabled
    }

    public static let devinCLI = CLIProfile(
        id: "devin-cli",
        name: "Devin CLI",
        binary: "devin",
        model: "swe-2.1",
        argsTemplate: "--process-model in-process --model {{model}} --permission-mode {{permission_mode}} --prompt-file {{prompt_file}}",
        permissionMode: .normal,
        enabled: true
    )
}
