import Foundation
import Testing
@testable import OvernotesCore

/// Replays a conversion on a plain-text model of the note.
private func result(of conversion: Conversion, on prefix: String, typing typed: Character) -> String {
    var text = Array(prefix)
    var selected = 0
    for keystroke in conversion.keystrokes {
        switch keystroke {
        case .typed: text.append(typed)
        case .deleteBackward: text.removeLast()
        case .selectBackward: selected += 1
        case .moveRight: selected = 0
        case .command(.paste):
            text.removeLast(selected)
            text += conversion.paste!.runs.flatMap { Array($0.text) }
            selected = 0
        case .command: break
        }
    }
    return String(text)
}

/// - Parameter content: The runs between the markers, or nil if they are plain text.
private func convert(
    _ source: String, surrounding: StyledRun = StyledRun(""), inHeading: Bool = false, content: [StyledRun]? = nil
) -> (Conversion, String) {
    let typed = source.last!, prefix = String(source.dropLast())
    let trigger = MarkdownTrigger.completed(by: typed, after: prefix)!
    var plain: [StyledRun] = []
    if case .inline(_, _, let range) = trigger { plain = [StyledRun(prefix.substring(utf16: range))] }
    let conversion = Conversion(
        trigger, after: prefix, surrounding: surrounding, inHeading: inHeading, content: content ?? plain)
    return (conversion, result(of: conversion, on: prefix, typing: typed))
}

@Suite struct Conversions {
    @Test(arguments: [
        ("# ", ""), ("### ", ""), ("[x] ", ""), ("> ", ""),
        ("say **bold**", "say bold"),
        ("👩‍👩‍👧 *đậm*", "👩‍👩‍👧 đậm"),
        ("~~👍🏽 gone~~", "👍🏽 gone"),
        ("a `mark`", "a mark"),
        ("see [docs](a.dev)", "see docs"),
    ])
    func leavesOnlyTheContent(source: String, expected: String) {
        #expect(convert(source).1 == expected)
    }

    @Test func typesTheTriggerFirstSoUndoRestoresIt() {
        #expect(convert("**b**").0.keystrokes.first == .typed)
    }

    @Test(arguments: [
        ("# ", [NotesCommand.title]), ("## ", [.heading]), ("### ", [.subheading]), ("``` ", [.monostyled]),
        ("[] ", [.checklist]), ("> ", [.blockQuote, .body]), ("`x`", [.paste, .highlight, .highlight]),
    ])
    func usesTheCommands(source: String, expected: [NotesCommand]) {
        let commands = convert(source).0.keystrokes.compactMap { keystroke -> NotesCommand? in
            if case .command(let command) = keystroke { command } else { nil }
        }
        #expect(commands == expected)
    }

    @Test func keepsAHighlightThatIsAlreadyThere() {
        var marked = StyledRun("b")
        marked.highlight = .blue
        let (conversion, _) = convert("a `b`", surrounding: marked, content: [marked])
        #expect(conversion.paste?.runs == [marked])
        #expect(conversion.keystrokes.last == .command(.paste))
    }

    @Test func switchesOffEveryStyleTheCaretInherits() {
        let (italic, _) = convert("**a b**", content: [StyledRun("a "), StyledRun("b").adding(.italic)])
        #expect(italic.keystrokes.suffix(2) == [.command(.bold), .command(.italic)])

        let (nested, _) = convert("**a b**", content: [StyledRun("a "), StyledRun("b").adding(.strikethrough)])
        #expect(nested.paste?.runs.last == StyledRun(" "))
        #expect(nested.keystrokes.last == .deleteBackward)
    }

    @Test func boldEndsAfterTheClosingMarker() {
        #expect(convert("**b**").0.keystrokes.last == .command(.bold))
        #expect(convert("**b**", surrounding: StyledRun("").adding(.bold)).0.keystrokes.last == .command(.paste))
    }

    @Test func boldInHeadingOnlyDropsTheMarkers() {
        let (conversion, _) = convert("**b**", inHeading: true)
        #expect(conversion.keystrokes.last == .command(.paste))
        #expect(conversion.paste?.runs == [StyledRun("b")])
    }

    @Test func checkedItemIsPastedChecked() {
        #expect(convert("[x] ").0.paste?.isCheckedItem == true)
    }

    @Test func linkKeepsItsAddress() {
        #expect(convert("[docs](a.dev)").0.paste?.runs.first?.link == URL(string: "https://a.dev"))
    }
}

@Suite struct RichText {
    @Test func encodesTextAndRuns() {
        let data = NotesRichText.encode([StyledRun("a"), StyledRun("b").adding(.bold)])
        #expect(Array(data) == [0x12, 2, 0x61, 0x62, 0x2a, 2, 0x08, 1, 0x2a, 4, 0x08, 1, 0x28, 1])
    }

    /// `NoteBody` is held to data that Notes encoded, so it can vouch for ours.
    @Test func readsBackAsWritten() throws {
        var bold = StyledRun("đậm "), struck = StyledRun("👍🏽"), marked = StyledRun("x"), link = StyledRun("docs")
        bold.bold = true
        bold.underline = true
        struck.italic = true
        struck.strikethrough = true
        marked.highlight = .mint
        link.link = URL(string: "https://a.dev/x")
        let runs = [bold, struck, marked, link]

        let paragraphs = try NoteBody(compressed: Run.document(NotesRichText.encode(runs, isCheckedItem: true))).paragraphs

        #expect(paragraphs.count == 1)
        #expect(paragraphs.first?.style == .checklist)
        #expect(paragraphs.first?.isChecked == true)
        #expect(paragraphs.first?.spans.map(\.run) == runs)
    }
}
