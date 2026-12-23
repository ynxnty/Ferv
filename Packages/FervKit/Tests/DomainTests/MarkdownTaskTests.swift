import Domain
import Testing

private let task = MarkdownTask(line: 2, text: "test")

@Test func onlyTheCheckboxOfTheTaskChanges() {
    let body = "Intro [ ]\r\n- [ ] build\r\n  * [ ] test\r\n\r\ntrailing  \r\n"
    #expect(task.setting(done: true, in: body) == "Intro [ ]\r\n- [ ] build\r\n  * [x] test\r\n\r\ntrailing  \r\n")
    #expect(task.setting(done: false, in: "a\nb\n- [X] test") == "a\nb\n- [ ] test")
    #expect(task.setting(done: true, in: "a\nb\n> - [ ] test") == "a\nb\n> - [x] test")
}

@Test func aTaskIsFoundAfterTheTextAroundItChanged() {
    #expect(task.setting(done: true, in: "New first line\n\n\n- [x] build\n- [ ] test\n\nmore")
        == "New first line\n\n\n- [x] build\n- [x] test\n\nmore")
    // Somebody else already checked it.
    #expect(task.setting(done: true, in: "- [x] test") == "- [x] test")
}

@Test func anUncertainTaskIsNotTouched() {
    #expect(task.setting(done: true, in: "- [ ] tests") == nil)
    #expect(task.setting(done: true, in: "- [ ] test\n- [ ] test") == nil)
    #expect(task.setting(done: true, in: "```\n\n- [ ] test\n```") == nil)
    // With duplicates, the line decides.
    #expect(task.setting(done: true, in: "- [ ] test\n\n- [ ] test") == "- [ ] test\n\n- [x] test")
}
