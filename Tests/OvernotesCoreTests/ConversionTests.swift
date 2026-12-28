import Foundation
import Testing
@testable import OvernotesCore

/// A model of the note that knows only text, for replaying a plan.
private struct Replay {
    /// Text on both sides, which the edit must leave alone.
    private static let before = "« ", after = " »"

    private var cells: [Character]
    private var caret: Int
    /// The changes still to come when the caret and the length say that the edit is done,
    /// or nil if they never do.
    private(set) var leftWhenDone: [Keystroke]?

    /// - Parameter source: ends with the typed character.
    init(_ plan: KeyPlan, typing source: String) {
        cells = Array(Self.before + source.dropLast() + Self.after)
        caret = cells.count - Self.after.count
        let end = Self.length(of: cells[..<caret]) + plan.caretOffset
        let maximum = Self.length(of: cells[...]) + plan.maximumGrowth
        var isDone: Bool {
            Self.length(of: cells[..<caret]) == end && Self.length(of: cells[...]) <= maximum
        }
        for keystroke in plan.keystrokes {
            if keystroke.changesText { leftWhenDone?.append(keystroke) }
            press(keystroke, typed: source.last!, item: plan.checkedItem)
            if isDone, leftWhenDone == nil { leftWhenDone = [] }
        }
    }

    /// What became of the source, or nil if the text around it changed.
    var line: String? {
        let text = String(cells)
        guard text.hasPrefix(Self.before), text.hasSuffix(Self.after) else { return nil }
        return String(text.dropFirst(Self.before.count).dropLast(Self.after.count))
    }

    private static func length(of cells: ArraySlice<Character>) -> Int { String(cells).utf16.count }

    private mutating func press(_ keystroke: Keystroke, typed: Character, item: StyledRun?) {
        switch keystroke {
        case .typed: insert(String(typed))
        case .deleteBackward:
            caret -= 1
            cells.remove(at: caret)
        case .deleteForward: cells.remove(at: caret)
        case .moveLeft: caret -= 1
        case .command(let command): if command == .paste { insert(item!.text) }
        }
    }

    private mutating func insert(_ text: String) {
        cells.insert(contentsOf: text, at: caret)
        caret += text.count
    }
}

extension Keystroke {
    fileprivate var changesText: Bool {
        switch self {
        case .typed, .deleteBackward, .deleteForward, .command(.paste): true
        case .moveLeft, .command: false
        }
    }
}

/// - Parameter content: The runs between the markers, or nil if they are plain text.
private func convert(
    _ source: String, heading: NotesRichText.Paragraph? = nil, content: [StyledRun]? = nil,
    caretMatchesContent: Bool = true, endsAsItBegins: Bool = true
) -> Conversion? {
    let prefix = String(source.dropLast())
    guard case .inline(let style, let range, let contentRange) = MarkdownTrigger.completed(by: source.last!, after: prefix)
    else { return nil }
    return Conversion(
        style, over: range, in: prefix, heading: heading,
        content: content ?? [StyledRun(prefix.substring(utf16: contentRange))],
        caretMatchesContent: caretMatchesContent, endsAsItBegins: endsAsItBegins)
}

extension Conversion {
    fileprivate var swap: Swap? { if case .swap(let swap) = self { swap } else { nil } }
    fileprivate var paste: Paste? { if case .paste(let paste) = self { paste } else { nil } }
    fileprivate var plan: KeyPlan? { if case .keys(let plan) = self { plan } else { nil } }
}

@Suite struct Conversions {
    @Test(arguments: [
        ("say **bold**", "bold", NotesCommand.bold), ("👩‍👩‍👧 *đậm*", "đậm", .italic), ("a `mark`", "mark", .highlight),
        ("a ~~b c~~", "b c", .strikethrough), ("~~👍🏽 gone~~", "👍🏽 gone", .strikethrough),
        // Notes counts these in its own way, which only matters for key presses.
        ("**ทำ**", "ทำ", .bold), ("~~हिन्दी~~", "हिन्दी", .strikethrough),
    ])
    func swapsTextInASingleStyle(source: String, content: String, command: NotesCommand) throws {
        let swap = try #require(convert(source)?.swap)
        let prefix = String(source.dropLast())
        #expect(swap.content == content)
        #expect(swap.command == command)
        #expect(swap.source.upperBound == prefix.utf16.count)
        #expect(MarkdownTrigger.completed(by: source.last!, after: prefix.substring(utf16: swap.source)) != nil)
    }

    @Test func swapsWithoutACommandWhereTheStyleIsThereAlready() {
        var marked = StyledRun("b"), struck = StyledRun("b")
        marked.highlight = .blue
        struck.strikethrough = true
        #expect(convert("a `b`", content: [marked])?.swap?.command == .some(nil))
        #expect(convert("a ~~b~~", content: [struck])?.swap?.command == .some(nil))
        #expect(convert("**b**", heading: .heading)?.swap?.command == .some(nil))
        #expect(convert("*b*", heading: .heading)?.swap?.command == .italic)
    }

    @Test(arguments: [
        ("see [docs](a.dev)", "docs", 4..<16), ("[👍🏽 gone](a.dev)", "👍🏽 gone", 0..<17), ("[မြန်မာ](a.dev)", "မြန်မာ", 0..<14),
    ])
    func pastesLinks(source: String, name: String, range: Range<Int>) throws {
        let paste = try #require(convert(source)?.paste)
        // Without the last character, which is still to be typed.
        #expect(paste.source == range)
        #expect(paste.content.map(\.text) == [name])
        #expect(paste.content.first?.link == URL(string: "https://a.dev"))
        #expect(!paste.highlights && !paste.typesLastCharacter)
    }

    @Test func pastesTextInSeveralStyles() {
        let content = [StyledRun("a "), StyledRun("b").adding(.italic)]
        for (source, style) in [("**a b**", InlineStyle.bold), ("~~a b~~", .strikethrough)] {
            let paste = convert(source, content: content, caretMatchesContent: false)?.paste
            #expect(paste?.content == content.map { $0.adding(style) })
            #expect(paste?.highlights == false)
        }
    }

    @Test func pastedItalicsKeepAHeadingBold() {
        let run = convert("*b*", heading: .heading, caretMatchesContent: false)?.paste?.content.first
        #expect(run?.italic == true)
        #expect(run?.bold == true)
    }

    @Test func highlightKeepsOtherStyles() {
        let content = [StyledRun("b "), StyledRun("c").adding(.bold)]
        let paste = convert("a `b c`", content: content, caretMatchesContent: false)?.paste
        #expect(paste?.content == content)
        #expect(paste?.highlights == true)
    }

    @Test func highlightsTextThatIsOnlyPartlyHighlighted() {
        var marked = StyledRun("a")
        marked.highlight = .blue
        #expect(convert("`ab`", content: [marked, StyledRun("b")], caretMatchesContent: false)?.paste?.highlights == true)
        #expect(convert("`a`", content: [marked], caretMatchesContent: false)?.paste?.highlights == false)
    }

    /// Text typed next takes on the style of what is deleted last.
    @Test(arguments: [true, false])
    func endsWithACharacterInTheSurroundingStyle(endsAsItBegins: Bool) {
        let content = [StyledRun("a "), StyledRun("b").adding(.bold)]
        let paste = convert("*a b*", content: content, caretMatchesContent: false, endsAsItBegins: endsAsItBegins)?.paste
        #expect(paste?.typesLastCharacter == !endsAsItBegins)
    }

    /// Notes takes a different number of key presses to delete these than they have characters.
    @Test(arguments: ["*ทำ*", "`မာ`"])
    func leavesTextAloneThatEndsInACharacterItCannotDelete(source: String) {
        #expect(convert(source) == nil)
    }
}

@Suite struct LineMarkers {
    private func plan(_ source: String) -> KeyPlan? {
        let prefix = String(source.dropLast())
        let text = NSAttributedString(string: prefix, attributes: [.accessibilityStyleName: "Body"])
        return MarkdownTrigger.completed(by: source.last!, after: prefix)
            .flatMap { Conversion($0, after: prefix, describedAs: text) { _ in nil } }?.plan
    }

    @Test(arguments: [
        ("# ", [NotesCommand.title]), ("## ", [.heading]), ("### ", [.subheading]), ("``` ", [.monostyled]),
        ("[] ", [.checklist]), ("> ", [.blockQuote, .body]), ("[x] ", [.paste]),
    ])
    func goAwayAndRunTheirCommands(source: String, expected: [NotesCommand]) throws {
        let plan = try #require(plan(source))
        let replay = Replay(plan, typing: source)
        #expect(replay.line == "")
        #expect(plan.keystrokes.compactMap { if case .command(let command) = $0 { command } else { nil } } == expected)
        // A checked item may come with a line break, so its last delete goes unnoticed.
        #expect(replay.leftWhenDone == (source == "[x] " ? [.deleteForward] : []))
        // Undo then brings back exactly what was typed.
        #expect(plan.keystrokes.first == .typed)
    }

    @Test func checkedItemIsPastedChecked() {
        #expect(plan("[x] ")?.checkedItem != nil)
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

        let paragraphs = try NoteBody(compressed: Run.document(NotesRichText.encode(runs, as: .checkedItem))).paragraphs

        #expect(paragraphs.count == 1)
        #expect(paragraphs.first?.style == .checklist)
        #expect(paragraphs.first?.isChecked == true)
        #expect(paragraphs.first?.spans.map(\.run) == runs)

        for (paragraph, style) in [(NotesRichText.Paragraph.title, NoteBody.Paragraph.Style.title), (.heading, .heading), (.subheading, .subheading)] {
            let headings = try NoteBody(compressed: Run.document(NotesRichText.encode(runs, as: paragraph))).paragraphs
            #expect(headings.map(\.style) == [style])
        }
    }
}
