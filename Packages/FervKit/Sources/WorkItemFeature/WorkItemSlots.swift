import Domain
import SwiftUI

/// Places in the work item views that `App` fills with views from other features (ADR 0005).
public struct WorkItemSlots {
    /// Blocks at the top of the metadata sidebar.
    public var metadata: @MainActor (WorkItemDetail) -> AnyView = { _ in AnyView(EmptyView()) }

    public init() {}
}

public extension EnvironmentValues {
    @Entry var workItemSlots = WorkItemSlots()
}
