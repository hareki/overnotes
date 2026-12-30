import AppKit
import Testing
@testable import OvernotesCore

/// Text with the attributes that Notes gives it through Accessibility.
private func described(_ runs: (String, [NSAttributedString.Key: Any])...) -> StyledText {
    StyledText(described: attributed(runs))
}

/// Text in a block quote, with the attributes that its RTF has.
private func quoted(_ runs: (String, [NSAttributedString.Key: Any])...) throws -> StyledText {
    try #require(StyledText(quoted: attributed(runs)))
}

private func attributed(_ runs: [(String, [NSAttributedString.Key: Any])]) -> NSAttributedString {
    runs.reduce(into: NSMutableAttributedString()) {
        $0.append(NSAttributedString(string: $1.0, attributes: $1.1))
    }
}

private func look(
    _ style: String? = "Body", font: String = ".AppleSystemUIFont", list: String? = nil,
    with others: [NSAttributedString.Key: Any] = [:]
) -> [NSAttributedString.Key: Any] {
    var attributes = others
    attributes[.accessibilityFont] = ["AXFontName": font]
    attributes[.accessibilityStyleName] = style
    attributes[.accessibilityListItemPrefix] = list.map { NSAttributedString(string: $0) }
    return attributes
}

private let bold = ".AppleSystemUIFontEmphasized", italic = ".AppleSystemUIFontItalic"
private let boldItalic = ".AppleSystemUIFontEmphasizedItalic"

@Suite struct ReadingStyles {
    @Test(arguments: [
        ("Title", nil, NotesCommand.title), ("Heading", nil, .heading), ("Subheading", nil, .subheading),
        ("Body, Purple highlight", nil, .body), ("Fixed width", nil, .monostyled), ("Unheard of", nil, nil),
        (nil, "checklist item, incomplete", .checklist), (nil, "dash", .dashedList), ("Body", "bullet", .bulletedList),
        (nil, "1.", .numberedList),
    ] as [(String?, String?, NotesCommand?)])
    func paragraphStyle(name: String?, list: String?, expected: NotesCommand?) {
        #expect(SelectionStyles(of: described(("text", look(name, list: list)))).paragraph == expected)
    }

    @Test func readsBlockQuotesFromTheirRTF() throws {
        let styles = SelectionStyles(of: try quoted(("struck", [.strikethroughStyle: 1]), (" ", [:])))
        #expect(styles.paragraph == .blockQuote)
        #expect(styles.inline == [.strikethrough])
    }

    @Test func showsOnlyStylesThatAllOfTheTextHas() {
        let link: [NSAttributedString.Key: Any] = [.accessibilityLink: URL(string: "https://a.dev")!]
        let underlined: [NSAttributedString.Key: Any] = [.accessibilityUnderline: 1, .accessibilityStrikethrough: true]
        #expect(SelectionStyles(of: described(
            ("both", look(font: boldItalic)), (" ", look()), ("bold", look(font: bold)))).inline == [.bold])
        #expect(SelectionStyles(of: described(("docs", look(with: link)))).inline == [.addLink])
        #expect(SelectionStyles(of: described(("text", look(with: underlined)))).inline == [.underline, .strikethrough])
        let pink = look("Body, Pink highlight"), mint = look("Body, Mint highlight")
        #expect(SelectionStyles(of: described(("two", pink), (" ", look()), ("colors", mint))).inline == [.highlight])
        #expect(SelectionStyles(of: described(("marked", pink), ("plain", look()))).inline.isEmpty)
    }

    @Test func headingsAreBoldOnlyInItalics() {
        #expect(SelectionStyles(of: described(("a", look("Title", font: bold)))).inline.isEmpty)
        #expect(SelectionStyles(of: described(("a", look("Title", font: boldItalic)))).inline == [.bold, .italic])
        // Every run goes by its own paragraph.
        #expect(SelectionStyles(of: described(("a\n", look(font: bold)), ("b", look("Title", font: bold)))).inline.isEmpty)
    }
}

@Suite struct ReadingTheZoom {
    private func zoom(ofTextAt sizes: Double...) -> Double? {
        attributed(sizes.map { ("text", [.accessibilityFont: ["AXFontSize": $0]]) }).notesZoom
    }

    @Test func goesByTheSizeOfBodyText() {
        #expect(zoom(ofTextAt: 20, 13) == 1)
        #expect(zoom(ofTextAt: 23.33333333333334, 18.66666666666667, 15.16666666666667) == 7.0 / 6)
        #expect(zoom(ofTextAt: 39) == 3)
    }

    @Test func ignoresSizesPickedByHand() {
        #expect(zoom(ofTextAt: 16 * 1.5, 14 * 1.5, 13 * 1.5) == 1.5)
    }

    @Test func isUnknownWithoutBodyText() {
        #expect(zoom(ofTextAt: 20) == nil)
        #expect(attributed([("quote", [:])]).notesZoom == nil)
    }

    /// Or a title at one zoom would pass for body text at another.
    @Test func noOtherStyleComesOutAtTheSizeOfBodyText() {
        let levels: [Double] = [0.5, 0.75, 5 / 6, 1, 7 / 6, 1.25, 1.5, 5 / 3, 1.75, 2, 2.5, 3]
        for style in [NoteBody.Paragraph.Style.title, .heading, .monostyled] {
            for level in levels { #expect(zoom(ofTextAt: style.fontSize * level) == nil) }
        }
    }
}

/// - Parameter source: ends with the typed character.
func plan(_ source: String, as text: StyledText) -> Conversion? {
    let prefix = String(source.dropLast())
    return MarkdownTrigger.completed(by: source.last!, after: prefix).flatMap {
        Conversion($0, after: prefix, describedAs: text)
    }
}

@Suite struct Planning {
    @Test(arguments: ["# ", "[x] ", "**b**", "`b`"])
    func leavesMonostyledTextAlone(source: String) {
        #expect(plan(source, as: described((String(source.dropLast()), look("Fixed width")))) == nil)
    }

    @Test func onlyDropsTheMarkerOfAStyleThatIsAlreadyThere() throws {
        let dropped: [Keystroke] = [.typed, .deleteBackward, .deleteBackward, .deleteBackward]
        let checklist = described(("[]", look(nil, list: "checklist item, completed")))
        #expect(plan("[] ", as: checklist)?.plan?.keystrokes == dropped)
        #expect(plan("[] ", as: described(("[]", look())))?.plan?.keystrokes == dropped + [.command(.checklist)])
        #expect(plan("> ", as: try quoted((">", [:])))?.plan?.keystrokes == dropped.dropLast())
        #expect(plan("> ", as: described((">", look())))?.plan?.keystrokes.last == .command(.body))
    }

    @Test func keepsTheStylesBetweenTheMarkers() {
        let url = URL(string: "https://a.dev")!
        let text = described(
            ("say **a ", look()), ("b", look(font: italic)), ("c", look(with: [.accessibilityLink: url])), ("*", look()))
        #expect(plan("say **a bc**", as: text)?.paste?.content == [
            StyledRun("a ").adding(.bold), StyledRun("b").adding(.italic).adding(.bold),
            StyledRun("c").adding(.link(url)).adding(.bold),
        ])
    }

    /// Swapped text looks like the character in front of the caret.
    @Test func swapsOnlyWhereTheCaretLooksLikeTheContent() {
        #expect(plan("`b`", as: described(("`b", look())))?.swap != nil)
        #expect(plan("a `b`", as: described(("a `b", look(font: bold))))?.swap != nil)
        #expect(plan("a `b`", as: described(("a", look(font: bold)), (" `b", look())))?.swap != nil)
        #expect(plan("a `b`", as: described(("a ", look(font: bold)), ("`b", look())))?.paste != nil)
        #expect(plan("a `b`", as: described(("a `", look()), ("b", look(font: bold))))?.paste != nil)
    }

    /// Text typed next takes on the style of what is deleted last.
    @Test func typesTheLastCharacterOnlyIfTheSourceEndsInAnotherStyle() {
        let both = described(("*a ", look()), ("b", look(font: bold)))
        #expect(plan("*a b*", as: both)?.paste?.typesLastCharacter == true)
        let middle = described(("**a ", look()), ("b", look(font: italic)), ("*", look()))
        #expect(plan("**a b**", as: middle)?.paste?.typesLastCharacter == false)
    }

    @Test func headingsAreBoldAlready() {
        let conversion = plan("**b**", as: described(("**b*", look("Title", font: bold))))
        #expect(conversion == .swap(.init(source: 0..<4, content: "b", command: nil)))
    }

    @Test func pastesKeepAHeading() {
        #expect(plan("[a](b.dev)", as: described(("[a](b.dev", look("Title", font: bold))))?.paste?.heading == .title)
        #expect(plan("[a](b.dev)", as: described(("[a](b.dev", look())))?.paste?.heading == nil)
    }

    @Test func refusesToLoseAttachments() {
        #expect(plan("**a\u{FFFC}**", as: described(("**a\u{FFFC}*", look()))) == nil)
        #expect(plan("[a](b.dev/\u{FFFC})", as: described(("[a](b.dev/\u{FFFC}", look()))) == nil)
    }

    @Test func refusesADescriptionOfOtherText() {
        #expect(plan("a **b**", as: described(("a **", look()))) == nil)
        #expect(plan("a **b**", as: described(("a **c*", look()))) == nil)
    }

    @Test func keepsTheStyleOfQuotedText() throws {
        let struck: [NSAttributedString.Key: Any] = [.strikethroughStyle: 1]
        let b = StyledRun("b").adding(.strikethrough)
        // A quote in a single style, one with another style in front, and one with several.
        #expect(plan("a **b**", as: try quoted(("a **b*", struck)))?.swap != nil)
        #expect(plan("a **b**", as: try quoted(("a ", [:]), ("**b*", struck)))?.paste?.content == [b.adding(.bold)])
        let several = try quoted(("**a ", [:]), ("b", struck), ("*", [:]))
        #expect(plan("**a b**", as: several)?.paste?.content == [StyledRun("a ").adding(.bold), b.adding(.bold)])
    }

    @Test func readsTheStyleOfQuotedText() {
        let font = NSFontManager.shared.convert(.systemFont(ofSize: 15), toHaveTrait: [.boldFontMask, .italicFontMask])
        let run = StyledRun("", rtfAttributes: [
            .font: font, .strikethroughStyle: 1, .textHighlightStyle: NSAttributedString.TextHighlightStyle.default,
            .textHighlightColorScheme: NSAttributedString.TextHighlightColorScheme.blue,
        ])
        #expect(run?.bold == true && run?.italic == true && run?.strikethrough == true && run?.underline == false)
        #expect(run?.highlight == .blue)
        let unknown: [NSAttributedString.Key: Any] = [.textHighlightStyle: NSAttributedString.TextHighlightStyle.default]
        #expect(StyledRun("", rtfAttributes: unknown) == nil)
        #expect(StyledText(quoted: NSAttributedString(string: "a", attributes: unknown)) == nil)
    }
}
