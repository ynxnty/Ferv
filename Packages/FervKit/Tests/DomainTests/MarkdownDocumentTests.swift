import Domain
import Testing

private func blocks(_ text: String) -> [MarkdownBlock] { MarkdownDocument(text).blocks }

@Test func headingsParagraphsAndDividers() {
    #expect(blocks("## Steps\r\nfirst\nsecond\n\nthird\n\n---\n#hashtag") == [
        .heading(level: 2, text: "Steps"),
        .paragraph("first\nsecond"),
        .paragraph("third"),
        .divider,
        .paragraph("#hashtag"),
    ])
}

@Test func listsKeepNestingMarkersAndContinuationLines() {
    #expect(blocks("- one\n  more\n  - two\n    - three\n- four\n\n3. a\n4. b") == [
        .listItem(level: 0, marker: .bullet, text: "one\nmore"),
        .listItem(level: 1, marker: .bullet, text: "two"),
        .listItem(level: 2, marker: .bullet, text: "three"),
        .listItem(level: 0, marker: .bullet, text: "four"),
        .listItem(level: 0, marker: .number(3), text: "a"),
        .listItem(level: 0, marker: .number(4), text: "b"),
    ])
}

@Test func tasksRememberTheirSourceLine() {
    #expect(blocks("Intro\n\n- [ ] open\n- [X] done\n* [] not a task") == [
        .paragraph("Intro"),
        .listItem(level: 0, marker: .task(done: false, line: 2), text: "open"),
        .listItem(level: 0, marker: .task(done: true, line: 3), text: "done"),
        .listItem(level: 0, marker: .bullet, text: "[] not a task"),
    ])
}

@Test func codeBlocksAreNotInterpreted() {
    #expect(blocks("```swift\n# no\n- [ ] no\n\n```\nafter\n~~~\nopen ended") == [
        .code(language: "swift", text: "# no\n- [ ] no\n"),
        .paragraph("after"),
        .code(language: nil, text: "open ended"),
    ])
    #expect(blocks("- item\n  ```\n  let a = 1\n    b\n  ```") == [
        .listItem(level: 0, marker: .bullet, text: "item"),
        .code(language: nil, text: "let a = 1\n  b"),
    ])
}

@Test func quotesContainBlocksAndKeepTaskLines() {
    #expect(blocks("text\n> # Title\n> - [ ] task\n\nend") == [
        .paragraph("text"),
        .quote([.heading(level: 1, text: "Title"), .listItem(level: 0, marker: .task(done: false, line: 2), text: "task")]),
        .paragraph("end"),
    ])
}

@Test func tablesAreSplitIntoCells() {
    #expect(blocks("| A | B |\n|---|:-:|\n| 1 | `a\\|b` |\n| 2 |\n\nnot | a table") == [
        .table(header: ["A", "B"], rows: [["1", "`a|b`"], ["2", ""]]),
        .paragraph("not | a table"),
    ])
}

@Test func htmlCommentsAreHidden() {
    #expect(blocks("<!-- template\n- [ ] hidden -->\nshown") == [.paragraph("shown")])
    #expect(blocks("```\n<!-- kept -->\n```") == [.code(language: nil, text: "<!-- kept -->")])
}

@Test func underlinedTextIsAHeading() {
    #expect(blocks("Title\n===\nPart\n---") == [.heading(level: 1, text: "Title"), .heading(level: 2, text: "Part")])
}
