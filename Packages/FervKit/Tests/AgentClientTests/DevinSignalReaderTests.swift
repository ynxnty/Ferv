import AgentClient
import Domain
import Foundation
import Testing

private func signal(_ body: String, end: String = "\u{07}") -> String { "\u{1B}]7501;\(body)\(end)" }

private func read(_ text: String, inPiecesOf size: Int = .max) -> [AgentSignal] {
    var reader = AgentClient().signalReader()
    var rest = Data(text.utf8)
    var signals: [AgentSignal] = []
    while !rest.isEmpty {
        signals += reader.read(Data(rest.prefix(size)))
        rest = Data(rest.dropFirst(size))
    }
    return signals
}

/// The sequence in docs/research/devin-cli.md: launch, work, an approval that is denied, a question, and completion.
private let transcript = [
    "\u{1B}[?25l\u{1B}]0;devin\u{07}Welcome",
    signal("state=idle:app=devin"),
    signal("state=working:app=devin:msg=UnVubmluZw=="),
    "\u{1B}[1;32mrunning\u{1B}[0m 実行中\r\n",
    signal("state=blocked:kind=permission:app=devin:msg=UnVuIGBscyc/", end: "\u{1B}\\"),
    signal("state=idle:app=devin", end: "\u{1B}\\"),
    signal("state=working:app=devin"),
    signal("state=blocked:kind=question:app=devin"),
    signal("state=working:app=devin"),
    signal("state=done:app=devin"),
].joined()

private let expected: [AgentSignal] = [
    .idle, .working, .waitingForApproval, .idle, .working, .waitingForAnswer, .working, .done,
]

@Test(arguments: [1, 2, 3, 7, 64, Int.max]) func readsSignalsHoweverTheOutputIsSplit(size: Int) {
    #expect(read(transcript, inPiecesOf: size) == expected)
}

@Test func ignoresOtherAndBrokenSequences() {
    #expect(read("\u{1B}]8;;https://example.com\u{07}link\u{1B}]8;;\u{07}") == [])
    #expect(read("state=working ]7501;state=working\u{07}") == [])
    #expect(read(signal("app=devin")) == [])
    // An unfinished command does not swallow the next one.
    #expect(read("\u{1B}]7501;state=wor" + signal("state=done")) == [.done])
    #expect(read("\u{1B}]52;c;" + String(repeating: "A", count: 200_000) + "\u{07}" + signal("state=idle")) == [.idle])
}

@Test func reportsStatesItDoesNotKnow() {
    #expect(read(signal("state=failed:app=devin")) == [.unrecognized("failed")])
    #expect(read(signal("state=clear")) == [.unrecognized("clear")])
    #expect(read(signal("state=blocked:kind=login")) == [.unrecognized("blocked:login")])
}
