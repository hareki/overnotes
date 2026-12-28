import AppKit
import Testing
@testable import OvernotesCore

/// Text with the attributes that Notes gives it through Accessibility.
private func described(_ runs: (String, [NSAttributedString.Key: Any])...) -> NSAttributedString {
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

    @Test func textWithoutADescriptionIsABlockQuote() {
        #expect(SelectionStyles(of: nil).paragraph == .blockQuote)
        #expect(SelectionStyles(of: nil).inline.isEmpty)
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
    }
}

@Suite struct Planning {
    private func plan(
        _ source: String, as text: NSAttributedString?,
        uniformStyle: @escaping (Range<Int>) -> StyledRun? = { _ in StyledRun("") }
    ) -> Conversion? {
        let prefix = String(source.dropLast())
        return MarkdownTrigger.completed(by: source.last!, after: prefix).flatMap {
            Conversion($0, after: prefix, describedAs: text, uniformStyle: uniformStyle)
        }
    }

    private func keys(_ conversion: Conversion?) -> KeyPlan? {
        if case .keys(let plan) = conversion { plan } else { nil }
    }

    private func paste(_ conversion: Conversion?) -> Conversion.Paste? {
        if case .paste(let paste) = conversion { paste } else { nil }
    }

    private func swaps(_ conversion: Conversion?) -> Bool? {
        conversion.map { if case .swap = $0 { true } else { false } }
    }

    @Test(arguments: ["# ", "[x] ", "**b**", "`b`"])
    func leavesMonostyledTextAlone(source: String) {
        #expect(plan(source, as: described((String(source.dropLast()), look("Fixed width")))) == nil)
    }

    @Test func onlyDropsTheMarkerOfAStyleThatIsAlreadyThere() {
        let dropped: [Keystroke] = [.typed, .deleteBackward, .deleteBackward, .deleteBackward]
        let checklist = described(("[]", look(nil, list: "checklist item, completed")))
        #expect(keys(plan("[] ", as: checklist))?.keystrokes == dropped)
        #expect(keys(plan("[] ", as: described(("[]", look()))))?.keystrokes == dropped + [.command(.checklist)])
        #expect(keys(plan("> ", as: nil))?.keystrokes == dropped.dropLast())
        #expect(keys(plan("> ", as: described((">", look()))))?.keystrokes.last == .command(.body))
    }

    @Test func keepsTheStylesBetweenTheMarkers() {
        let url = URL(string: "https://a.dev")!
        let text = described(
            ("say **a ", look()), ("b", look(font: italic)), ("c", look(with: [.accessibilityLink: url])), ("*", look()))
        #expect(paste(plan("say **a bc**", as: text))?.content == [
            StyledRun("a ").adding(.bold), StyledRun("b").adding(.italic).adding(.bold),
            StyledRun("c").adding(.link(url)).adding(.bold),
        ])
    }

    /// Swapped text looks like the character in front of the caret.
    @Test func swapsOnlyWhereTheCaretLooksLikeTheContent() {
        #expect(swaps(plan("`b`", as: described(("`b", look())))) == true)
        #expect(swaps(plan("a `b`", as: described(("a `b", look(font: bold))))) == true)
        #expect(swaps(plan("a `b`", as: described(("a", look(font: bold)), (" `b", look())))) == true)
        #expect(swaps(plan("a `b`", as: described(("a ", look(font: bold)), ("`b", look())))) == false)
        #expect(swaps(plan("a `b`", as: described(("a `", look()), ("b", look(font: bold))))) == false)
    }

    @Test func typesTheLastCharacterOnlyIfTheSourceEndsInAnotherStyle() {
        let both = described(("*a ", look()), ("b", look(font: bold)))
        #expect(paste(plan("*a b*", as: both))?.typesLastCharacter == true)
        let middle = described(("**a ", look()), ("b", look(font: italic)), ("*", look()))
        #expect(paste(plan("**a b**", as: middle))?.typesLastCharacter == false)
    }

    @Test func headingsAreBoldAlready() {
        let conversion = plan("**b**", as: described(("**b*", look("Title", font: bold))))
        #expect(conversion == .swap(.init(source: 0..<4, content: "b", command: nil)))
    }

    @Test func pastesKeepAHeading() {
        #expect(paste(plan("[a](b.dev)", as: described(("[a](b.dev", look("Title", font: bold)))))?.heading == .title)
        #expect(paste(plan("[a](b.dev)", as: described(("[a](b.dev", look()))))?.heading == nil)
    }

    @Test func refusesToLoseAttachments() {
        #expect(plan("**a\u{FFFC}**", as: described(("**a\u{FFFC}*", look()))) == nil)
        #expect(plan("[a](b.dev/\u{FFFC})", as: described(("[a](b.dev/\u{FFFC}", look()))) == nil)
    }

    @Test func keepsTheStyleOfQuotedText() {
        var struck = StyledRun("")
        struck.strikethrough = true
        // A quote in a single style, one with another style in front, and one with several.
        #expect(swaps(plan("a **b**", as: nil) { _ in struck }) == true)
        let pasted = plan("a **b**", as: nil) { $0 == 2..<6 ? struck : nil }
        #expect(paste(pasted)?.content == [{ var run = struck; run.text = "b"; return run.adding(.bold) }()])
        #expect(plan("a **b**", as: nil) { _ in nil } == nil)
    }

    @Test func readsTheStyleOfQuotedText() {
        let font = NSFontManager.shared.convert(.systemFont(ofSize: 15), toHaveTrait: [.boldFontMask, .italicFontMask])
        let run = StyledRun(rtfAttributes: [
            .font: font, .strikethroughStyle: 1, .textHighlightStyle: NSAttributedString.TextHighlightStyle.default,
            .textHighlightColorScheme: NSAttributedString.TextHighlightColorScheme.blue,
        ])
        #expect(run?.bold == true && run?.italic == true && run?.strikethrough == true && run?.underline == false)
        #expect(run?.highlight == .blue)
        #expect(StyledRun(rtfAttributes: [.textHighlightStyle: NSAttributedString.TextHighlightStyle.default]) == nil)
    }
}
