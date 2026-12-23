/// Tells the user about Sessions while Ferv is not in front.
@MainActor
public protocol SessionNotifying: AnyObject {
    /// Whether Ferv is in front, where its own display is enough.
    var isAppActive: Bool { get }
    /// Asks for permission the first time. Later calls do nothing.
    func requestPermission()
    /// Shows a notification that opens the item's Session. It replaces an earlier one for the same item.
    func notify(_ item: WorkItemID, title: String, body: String)
    /// Removes the notification of an item once it is out of date.
    func withdraw(_ item: WorkItemID)
}
