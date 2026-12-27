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
        _ source: String, as text: NSAttributedString?, isUniform: @escaping (Range<Int>) -> Bool = { _ in true }
    ) -> Conversion? {
        let prefix = String(source.dropLast())
        return MarkdownTrigger.completed(by: source.last!, after: prefix).flatMap {
            Conversion($0, after: prefix, describedAs: text, isUniform: isUniform)
        }
    }

    @Test(arguments: ["# ", "[x] ", "**b**", "`b`"])
    func leavesMonostyledTextAlone(source: String) {
        #expect(plan(source, as: described((String(source.dropLast()), look("Fixed width")))) == nil)
    }

    @Test func onlyDropsTheMarkerOfAStyleThatIsAlreadyThere() {
        let dropped: [Keystroke] = [.typed, .deleteBackward, .deleteBackward, .deleteBackward]
        #expect(plan("[] ", as: described(("[]", look(nil, list: "checklist item, completed"))))?.keystrokes == dropped)
        #expect(plan("[] ", as: described(("[]", look())))?.keystrokes == dropped + [.command(.checklist)])
        #expect(plan("> ", as: nil)?.keystrokes == dropped.dropLast())
        #expect(plan("> ", as: described((">", look())))?.keystrokes.last == .command(.body))
    }

    @Test func keepsTheStylesBetweenTheMarkers() {
        let url = URL(string: "https://a.dev")!
        let text = described(
            ("say **a ", look()), ("b", look(font: italic)), ("c", look(with: [.accessibilityLink: url])), ("*", look()))
        #expect(plan("say **a bc**", as: text)?.paste?.runs == [
            StyledRun("a ").adding(.bold), StyledRun("b").adding(.italic).adding(.bold),
            StyledRun("c").adding(.link(url)).adding(.bold),
        ])
    }

    @Test func carriesOnInTheStyleAroundTheMarkers() {
        #expect(plan("**b**", as: described(("**b*", look())))?.keystrokes.last == .command(.bold))
        #expect(plan("**b**", as: described(("**b*", look(font: bold))))?.keystrokes.last == .command(.paste))
    }

    @Test func refusesToLoseAttachments() {
        #expect(plan("**a\u{FFFC}**", as: described(("**a\u{FFFC}*", look()))) == nil)
    }

    @Test func putsBackQuotedTextOnlyIfItIsPlain() {
        var asked: [Range<Int>] = []
        let plain = plan("a **b**", as: nil) { asked.append($0); return true }
        #expect(plain?.paste?.runs == [StyledRun("b").adding(.bold)])
        #expect(asked == [2..<6])
        #expect(plan("a **b**", as: nil) { _ in false } == nil)
    }
}
