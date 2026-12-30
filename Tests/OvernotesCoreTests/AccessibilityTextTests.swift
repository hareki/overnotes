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
    _ style: String? = "Body", font: String = ".AppleSystemUIFont", size: Double? = nil, list: String? = nil,
    with others: [NSAttributedString.Key: Any] = [:]
) -> [NSAttributedString.Key: Any] {
    var attributes = others
    let described: [String: Any?] = ["AXFontName": font, "AXFontSize": size]
    attributes[.accessibilityFont] = described.compactMapValues(\.self)
    attributes[.accessibilityStyleName] = style
    attributes[.accessibilityListItemPrefix] = list.map { NSAttributedString(string: $0) }
    return attributes
}

private let bold = ".AppleSystemUIFontEmphasized", italic = ".AppleSystemUIFontItalic"
private let boldItalic = ".AppleSystemUIFontEmphasizedItalic"

@Suite struct ReadingStyles {
    @Test func tellsWhetherAnItemIsChecked() {
        #expect(described(("\n", look(nil, list: "checklist item, completed"))).isChecked == true)
        #expect(described(("\n", look(nil, list: "checklist item, incomplete"))).isChecked == false)
        #expect(described(("\n", look(nil, list: "dash"))).isChecked == nil)
        #expect(described(("\n", look())).isChecked == nil)
    }

    @Test(arguments: [
        ("Title", nil, NotesCommand.title), ("Heading", nil, .heading), ("Subheading", nil, .subheading),
        ("Body, Purple highlight", nil, .body), ("Fixed width", nil, .monostyled), ("Unheard of", nil, nil),
        (nil, "checklist item, incomplete", .checklist), (nil, "dash", .dashedList), ("Body", "bullet", .bulletedList),
        (nil, "1.", .numberedList),
    ] as [(String?, String?, NotesCommand?)])
    func paragraphStyle(name: String?, list: String?, expected: NotesCommand?) {
        #expect(SelectionStyles(of: described(("text", look(name, list: list)))).paragraph == Set([expected].compactMap(\.self)))
    }

    @Test func readsBlockQuotesFromTheirRTF() throws {
        let styles = SelectionStyles(of: try quoted(("struck", [.strikethroughStyle: 1]), (" ", [:])))
        #expect(styles.paragraph == [.blockQuote])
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

/// One at a time, as looking up fonts hangs for good once that blocks all threads that tests share.
@Suite(.serialized) struct Planning {
    @Test(arguments: ["# ", "[x] ", "**b**", "`b`"])
    func leavesMonostyledTextAlone(source: String) {
        #expect(plan(source, as: described((String(source.dropLast()), look("Fixed width")))) == nil)
    }

    @Test func leavesCodeInQuotesAlone() throws {
        let code: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)]
        let text = try quoted(("a `b", code))
        #expect(plan("a `b`", as: text) == nil)
        #expect(SelectionStyles(of: text).paragraph == [.monostyled, .blockQuote])
        // Emoji come in a font of their own.
        let emoji: [NSAttributedString.Key: Any] = [.font: NSFont(name: "AppleColorEmoji", size: 12)!]
        #expect(plan("🚀 a `b`", as: try quoted(("🚀", emoji), (" a `b", code))) == nil)
        // A font picked by hand makes no code.
        let menlo: [NSAttributedString.Key: Any] = [.font: NSFont(name: "Menlo-Regular", size: 13)!]
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont(name: "HelveticaNeue", size: 13)!]
        #expect(plan("npm run **a**", as: try quoted(("npm", menlo), (" run **a*", plain))) != nil)
    }

    /// The commands are switches. Whether a quote already has a checklist in it cannot be told.
    @Test func makesItemsWithoutRemovingOrUncheckingOne() throws {
        func commands(_ source: String, as text: StyledText) -> [NotesCommand]? {
            plan(source, as: text)?.plan?.keystrokes.compactMap { if case .command(let command) = $0 { command } else { nil } }
        }
        let open = look(nil, list: "checklist item, incomplete"), checked = look(nil, list: "checklist item, completed")
        #expect(commands("[] ", as: described(("[]", open))) == [])
        #expect(commands("[x] ", as: described(("[x]", open))) == [.markAsChecked])
        #expect(commands("[x] ", as: described(("[x]", checked))) == [])
        #expect(commands("[x] ", as: described(("[x]", look(nil, list: "dash")))) == [.checklist, .markAsChecked])
        #expect(commands("[] ", as: try quoted(("[]", [:]))) == [.body, .checklist])
        #expect(commands("[x] ", as: try quoted(("[x]", [:]))) == [.body, .checklist, .markAsChecked])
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
        #expect(plan("say **a bc**", as: text)?.paste?.content.runs == [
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

    @Test func keepsWhatWasPickedByHand() {
        let georgia = look(font: "Georgia-Bold", with: [.accessibilityForegroundColor: NSColor.red.cgColor])
        let superscript = look(size: 13 * 0.83, with: [.accessibilitySuperscript: 1])
        // A single edit keeps the look of all the text, but not of a part of it.
        #expect(plan("*a*", as: described(("*a", georgia)))?.swap != nil)
        let content = plan("*a b2*", as: described(("*a ", look()), ("b", georgia), ("2", superscript)))?.paste?.content.runs
        #expect(content?.map(\.fontName) == [nil, "Georgia", nil])
        #expect(content?.map(\.bold) == [false, true, false])
        #expect(content?.map(\.tint) == [nil, .init(red: 1, green: 0, blue: 0), nil])
        #expect(content?.map(\.superscript) == [0, 0, 1])
        #expect(plan("[a](b.dev)", as: described(("[a](b.dev", georgia)))?.paste?.content.runs.first?.tint != nil)
    }

    @Test func keepsWhatWasPickedByHandInQuotes() throws {
        let georgia: [NSAttributedString.Key: Any] = [.font: NSFont(name: "Georgia", size: 13)!, .foregroundColor: NSColor.red]
        // Helvetica Neue is what RTF has for the system font.
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont(name: "HelveticaNeue", size: 13)!]
        let content = plan("*a b*", as: try quoted(("*a ", plain), ("b", georgia)))?.paste?.content.runs
        #expect(content?.map(\.fontName) == [nil, "Georgia"])
        #expect(content?.last?.tint != nil)
    }

    /// Their real size depends on the zoom, and the address of the link is not known.
    @Test func refusesToLoseSizesAndLinks() {
        let large = look(size: 24), link = look(with: [.accessibilityLink: "an element that does not answer"])
        #expect(plan("**a b**", as: described(("**a ", look()), ("b", large), ("*", look()))) == nil)
        #expect(plan("[a](b.dev)", as: described(("[a](b.dev", large))) == nil)
        #expect(plan("**a b**", as: described(("**a ", look()), ("b", link), ("*", look()))) == nil)
        #expect(plan("a **b**", as: described(("a ", link), ("**b*", look())))?.paste != nil)
        // At any zoom, and in every style.
        for (style, size) in [("Body", 26.0), ("Title", 30), ("Heading", 12), ("Subheading", 19.5)] {
            #expect(plan("[a](b.dev)", as: described(("[a](b.dev", look(style, size: size)))) != nil, "\(style)")
        }
    }

    /// Notes names the font that draws a symbol, once it has opened the note again.
    @Test func symbolsAreNotInAFontPickedByHand() {
        for (symbol, font) in [("✔", "ZapfDingbatsITC"), ("☐", "AppleSymbols"), ("➜", "HelveticaNeue")] {
            let text = described(("**a ", look()), (symbol, look(font: font)), (" b*", look()))
            #expect(plan("**a \(symbol) b**", as: text)?.swap != nil, "\(symbol)")
        }
    }

    /// macOS puts characters that a font lacks in another one, and Notes then tells that one.
    @Test(arguments: [
        ("Menlo-Regular", "tiếng Việt"), ("Avenir-Book", "ế ẩm"), ("TrebuchetMS", "Đường phố"), ("Georgia", "a → b"),
        ("Helvetica", "→ ✅ done"), ("Georgia", "✅"), ("ComicSansMS", "🎉 tiếng Việt → ✔ 中文 xong"),
        ("Menlo-Bold", "tiếng Việt"), ("Avenir-Heavy", "a → ✔ b"), ("Georgia-BoldItalic", "✅ → ☐"),
        // Bold and italic faces can lack more, and so can a font whose accents are apart.
        ("AvenirNextCondensed-Bold", "tiếng Việt"), ("Menlo-Italic", "xong ✓"),
        ("Verdana", "cân đo".decomposedStringWithCanonicalMapping), ("HelveticaNeue", "bước 1 → bước 2"),
    ])
    func seesTheFontBehindTheOnesThatStandIn(name: String, content: String) throws {
        let source = "x **\(content)**"
        for size in [13.0, 14] {
            let text = NSTextStorage(
                string: String(source.dropLast()), attributes: [.font: try #require(NSFont(name: name, size: size))])
            text.fixAttributes(in: NSRange(location: 0, length: text.length))
            var runs: [(String, [NSAttributedString.Key: Any])] = []
            text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { font, range, _ in
                let font = font as! NSFont
                runs.append((text.attributedSubstring(from: range).string, look(font: font.fontName, size: font.pointSize)))
            }
            #expect(runs.count > 1)
            let described = StyledText(described: attributed(runs))
            #expect(Set(described.runs.map(\.fontName)).count == 1 && described.runs.first?.fontName != nil)
            #expect(plan(source, as: described)?.swap != nil, "\(size)")
            let rtf = try #require(text.rtf(from: NSRange(location: 0, length: text.length)))
            let quote = try #require(NSAttributedString(rtf: rtf, documentAttributes: nil))
            let quoted = try #require(StyledText(quoted: quote))
            // RTF puts letters and accents together.
            #expect(plan(quote.string + "*", as: quoted)?.swap != nil, "\(size)")
        }
    }

    @Test func tellsAPickedFontFromOneThatStandsIn() {
        func names(_ runs: (String, String)...) -> [String?] {
            StyledText(described: attributed(runs.map { ($0.0, look(font: $0.1)) })).runs.map(\.fontName)
        }
        let system = ".AppleSystemUIFont"
        #expect(names(("abc ", system), ("xyz", "Times-Roman"), (" d", system)) == [nil, "Times-Roman", nil])
        #expect(names(("Từ ", "Georgia"), ("xyz →", "Times-Roman")) == ["Georgia", "Times-Roman"])
        #expect(names(("→", "Times-Roman"), ("✅", ".AppleColorEmojiUI"), (" b", "Georgia")) == ["Georgia", "Georgia", "Georgia"])
        #expect(names(("*", "Avenir-Book"), ("→", "LucidaGrande"), ("đ", "Avenir-Book"), ("☐", "AppleSymbols"))
            == Array(repeating: "Avenir-Book", count: 4))
        #expect(names(("tiếng ", "Menlo-Regular"), ("Việt", system)) == ["Menlo-Regular", nil])
    }

    /// The bold face of many fonts has another name.
    @Test(arguments: [
        ("Avenir-Heavy", "Avenir-Book", true, false), ("HoeflerText-Black", "HoeflerText-Regular", true, false),
        ("MarkerFelt-Wide", "MarkerFelt-Thin", true, false), ("Georgia-BoldItalic", "Georgia", true, true),
        ("AvenirNext-Heavy", "AvenirNext-Heavy", true, false), ("Avenir-Light", "Avenir-Light", false, false),
        ("AvenirNext-MediumItalic", "AvenirNext-MediumItalic", false, true),
        ("No-Such-Bold", "No-Such-Bold", true, false),
    ])
    func keepsTheWeightOfAPickedFont(face: String, name: String, isBold: Bool, isItalic: Bool) {
        let run = StyledText(described: attributed([("a ", look()), ("big", look(font: face))])).runs.last
        #expect(run?.fontName == name && run?.bold == isBold && run?.italic == isItalic)
    }

    @Test func refusesToLoseSizesInHeadings() {
        // A heading is this large as well, at other zoom levels.
        for size in [12.0, 24, 48] {
            let text = described(
                ("**a ", look("Heading", size: 16)), ("b", look("Heading", size: size)), ("*", look("Heading", size: 16)))
            #expect(plan("**a b**", as: text) == nil, "\(size)")
        }
        // Text around a word in another size still converts.
        let text = described(("big", look(size: 24)), (" a **b*", look(size: 13)))
        #expect(plan("big a **b**", as: text)?.swap != nil)
    }

    @Test func refusesToLoseSizesInQuotes() throws {
        func quote(_ size: Double, around other: Double) throws -> StyledText {
            func font(_ size: Double) -> [NSAttributedString.Key: Any] { [.font: NSFont(name: "HelveticaNeue", size: size)!] }
            return try quoted(("**a ", font(size)), ("b", font(other)), ("*", font(size)))
        }
        // All that the font panel offers, most of which are also the size of a style at some zoom.
        for size in [9.0, 10, 11, 12, 14, 18, 24, 36, 48, 64, 72] {
            #expect(plan("**a b**", as: try quote(13, around: size)) == nil, "\(size)")
        }
        for size in [13.0, 16, 20, 26] {
            #expect(plan("**a b**", as: try quote(size, around: size))?.swap != nil, "\(size)")
        }
    }

    @Test func leavesTheColorsOfLinksAndHighlightsToNotes() {
        let blue: [NSAttributedString.Key: Any] = [.accessibilityForegroundColor: NSColor.systemBlue.cgColor]
        let link = look(with: blue.merging([.accessibilityLink: URL(string: "https://a.dev")!]) { $1 })
        let text = described(("**a", link), ("b", look("Body, Mint highlight", with: blue)), ("*", look()))
        #expect(plan("**ab**", as: text)?.paste?.content.runs.map(\.tint) == [nil, nil])
    }

    @Test func headingsAreBoldAlready() {
        let conversion = plan("**b**", as: described(("**b*", look("Title", font: bold))))
        #expect(conversion == .swap(.init(source: 0..<4, content: "b", command: nil)))
    }

    @Test func pastesKeepAHeading() {
        #expect(plan("[a](b.dev)", as: described(("[a](b.dev", look("Title", font: bold))))?.paste?.content.paragraph == .init(style: .title))
        #expect(plan("[a](b.dev)", as: described(("[a](b.dev", look())))?.paste?.content.paragraph == nil)
    }

    @Test func pastesKeepTheAlignment() {
        let centered: [NSAttributedString.Key: Any] = [.accessibilityAlignment: 2]
        for (style, expected) in [("Title", NoteBody.Paragraph.Style.title), ("Body", .body)] {
            let text = described(("[a](b.dev", look(style, with: centered)))
            #expect(plan("[a](b.dev)", as: text)?.paste?.content.paragraph == .init(style: expected, alignment: .center))
        }
        #expect(plan("[a](b.dev)", as: described(("[a](b.dev", look(list: "dash", with: centered))))?.paste?.content.paragraph == nil)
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
        #expect(plan("a **b**", as: try quoted(("a ", [:]), ("**b*", struck)))?.paste?.content.runs == [b.adding(.bold)])
        let several = try quoted(("**a ", [:]), ("b", struck), ("*", [:]))
        #expect(plan("**a b**", as: several)?.paste?.content.runs == [StyledRun("a ").adding(.bold), b.adding(.bold)])
    }

    @Test func readsTheStyleOfQuotedText() {
        let font = NSFontManager.shared.convert(.systemFont(ofSize: 15), toHaveTrait: [.boldFontMask, .italicFontMask])
        func quoted(_ attributes: [NSAttributedString.Key: Any]) -> StyledText? {
            StyledText(quoted: NSAttributedString(string: "a", attributes: attributes))
        }
        let run = quoted([
            .font: font, .strikethroughStyle: 1, .textHighlightStyle: NSAttributedString.TextHighlightStyle.default,
            .textHighlightColorScheme: NSAttributedString.TextHighlightColorScheme.blue,
        ])?.runs.first
        #expect(run?.bold == true && run?.italic == true && run?.strikethrough == true && run?.underline == false)
        #expect(run?.highlight == .blue)
        #expect(quoted([.textHighlightStyle: NSAttributedString.TextHighlightStyle.default]) == nil)
    }
}
