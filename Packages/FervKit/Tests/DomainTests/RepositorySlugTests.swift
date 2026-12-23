import Domain
import Testing

@Test func parsesOwnerAndName() {
    let slug = RepositorySlug(parsing: "acme/web")

    #expect(slug?.owner == "acme")
    #expect(slug?.name == "web")
    #expect(slug?.fullName == "acme/web")
}

@Test func parsesGitHubWebURLs() {
    #expect(RepositorySlug(parsing: "https://github.com/acme/web")?.fullName == "acme/web")
    #expect(RepositorySlug(parsing: "https://github.com/acme/web.git")?.fullName == "acme/web")
    #expect(RepositorySlug(parsing: "http://www.github.com/acme/web/")?.fullName == "acme/web")
    #expect(RepositorySlug(parsing: "github.com/acme/web")?.fullName == "acme/web")
}

@Test func parsesGitHubSSHURLs() {
    #expect(RepositorySlug(parsing: "git@github.com:acme/web.git")?.fullName == "acme/web")
    #expect(RepositorySlug(parsing: "ssh://git@github.com/acme/web.git")?.fullName == "acme/web")
}

@Test func comparesRepositoriesIgnoringCase() {
    let a = RepositorySlug(parsing: "Acme/Web")!
    let b = RepositorySlug(parsing: "acme/web")!

    #expect(a.fullName == "Acme/Web")
    #expect(a.matches(b))
}

@Test func rejectsInputsThatAreNotGitHubRepositories() {
    #expect(RepositorySlug(parsing: "") == nil)
    #expect(RepositorySlug(parsing: "acme") == nil)
    #expect(RepositorySlug(parsing: "acme/web/extra") == nil)
    #expect(RepositorySlug(parsing: "https://gitlab.com/acme/web") == nil)
    #expect(RepositorySlug(parsing: "git@gitlab.com:acme/web.git") == nil)
    #expect(RepositorySlug(parsing: "acme/") == nil)
    #expect(RepositorySlug(parsing: "acme/web with space") == nil)
}
