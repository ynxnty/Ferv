import Domain
import Testing

@Test func sameNumberInAnotherRepositoryIsADifferentItem() {
    let items = [
        WorkItemID(repository: "acme/web", number: 1): "web",
        WorkItemID(repository: "acme/api", number: 1): "api",
    ]

    #expect(items[WorkItemID(repository: "acme/api", number: 1)] == "api")
}
