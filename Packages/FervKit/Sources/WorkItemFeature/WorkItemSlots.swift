import Domain
import SwiftUI

/// Places in the work item views that `App` fills with views from other features (ADR 0005).
public struct WorkItemSlots {
    /// Blocks at the top of the metadata sidebar.
    public var metadata: @MainActor (WorkItemDetail) -> AnyView = { _ in AnyView(EmptyView()) }
    /// The state of an item's Session, shown in lists and on the Session tab.
    public var status: @MainActor (WorkItemID) -> AnyView = { _ in AnyView(EmptyView()) }
    /// Buttons next to the title.
    public var actions: @MainActor (WorkItemDetail) -> AnyView = { _ in AnyView(EmptyView()) }
    /// The Session tab. The tab is hidden for items without one.
    public var session: @MainActor (WorkItemDetail) -> AnyView? = { _ in nil }

    public init() {}
}

public extension EnvironmentValues {
    @Entry var workItemSlots = WorkItemSlots()
}
