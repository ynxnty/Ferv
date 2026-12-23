import Domain
import SwiftUI

/// Places in the work item views that `App` fills with views from other features (ADR 0005).
public struct WorkItemSlots {
    /// Blocks at the top of the metadata sidebar, such as the stage and the worktrees.
    public var metadata: @MainActor (WorkItemDetail) -> AnyView = { _ in AnyView(EmptyView()) }
    /// The agent an item is assigned to, listed with the people. Nil if there is none.
    public var assignedAgent: @MainActor (WorkItemID) -> AnyView? = { _ in nil }
    /// The state of an item's Session, shown in lists and on the Session tab.
    public var status: @MainActor (WorkItemID) -> AnyView = { _ in AnyView(EmptyView()) }
    /// Buttons next to the title.
    public var actions: @MainActor (WorkItemDetail) -> AnyView = { _ in AnyView(EmptyView()) }
    /// Asks for confirmation and then merges or closes an item, together with its Session.
    public var close: @MainActor (WorkItemDetail, ClosingModel.Action) -> Void = { _, _ in }
    /// The Session tab. The tab is hidden for items without one.
    public var session: @MainActor (WorkItemDetail) -> AnyView? = { _ in nil }

    public init() {}
}

public extension EnvironmentValues {
    @Entry var workItemSlots = WorkItemSlots()
}
