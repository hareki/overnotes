import OvernotesCore

/// Markdown to type into Notes, and what has to become of it.
///
/// Styled text is written as `[styles|text]`, with b, i, s, h and l for bold, italic,
/// strikethrough, highlight and link. Any paragraph style but Body comes first.
struct Case {
    let typed: String
    let expected: String
    /// The command in the Format menu for the paragraph to type in.
    var paragraph = NotesCommand.body
    /// Text that is there already, behind the caret.
    var tail = ""
    /// The text after a single Undo, if that is to be checked.
    var undone: String?
}

let cases = [
    // One style: a single edit.
    Case(typed: "say **bold**", expected: "say [b|bold]", undone: "say **bold*"),
    Case(typed: "*it*", expected: "[i|it]", undone: "*it"),
    Case(typed: "say ~~x y~~", expected: "say [s|x y]", undone: "say ~~x y~"),
    Case(typed: "~~x~~", expected: "[s|x] tail", tail: " tail"),
    Case(typed: "a `mark`", expected: "a [h|mark]", undone: "a `mark"),
    Case(typed: "**a** ~~b~~ `c` *d*", expected: "[b|a] [s|b] [h|c] [i|d]"),
    Case(typed: "~~👍🏽 ok~~", expected: "[s|👍🏽 ok]"),
    Case(typed: "**ทำ** x", expected: "[b|ทำ] x"),

    // Links and several styles: a paste.
    Case(typed: "see [ab](a.dev)", expected: "see [l|ab]", undone: "see [ab](a.dev"),
    Case(typed: "[ทำ](a.dev)", expected: "[l|ทำ] tail", tail: " tail"),
    Case(typed: "**a *b* c**", expected: "[b|a ][bi|b][b| c]", undone: "**a b c*"),
    Case(typed: "~~a *b* c~~", expected: "[s|a ][is|b][s| c] tail", tail: " tail"),
    Case(typed: "*a **b*** c", expected: "[i|a ][bi|b] c"),
    Case(typed: "~~**b**~~", expected: "[bs|b]"),
    Case(typed: "`a **b** c`", expected: "[h|a ][bh|b][h| c]"),
    Case(typed: "**[ab](a.dev) c**", expected: "[bl|ab][b| c]"),
    Case(typed: "**Note:**~~x~~", expected: "[b|Note:][s|x]"),

    // Other paragraphs, and the markers that make them.
    Case(typed: "# T", expected: "title: T"),
    Case(typed: "## H ~~b~~ *i*", expected: "heading: H [s|b] [bi|i]"),
    Case(typed: "## H [ab](a.dev)", expected: "heading: H [l|ab]"),
    Case(typed: "### S", expected: "subheading: S"),
    Case(typed: "[] todo ~~b~~", expected: "checklist: todo [s|b]"),
    Case(typed: "[x] done", expected: "checked: done"),
    Case(typed: "[x] ", expected: "checked: ", paragraph: .checklist),
    // Between other paragraphs, the line break decides on the style. At the end of a note there is none.
    Case(typed: "[x] done", expected: "checked: done\nafter", tail: "\nafter"),
    Case(typed: "[x] done", expected: "checked: done", paragraph: .dashedList),
    Case(typed: "[ab](a.dev)", expected: "checklist: [l|ab]", paragraph: .checklist),
    Case(typed: "a **b *c* d**", expected: "dashedList: a [b|b ][bi|c][b| d]", paragraph: .dashedList),
    Case(typed: "> q ~~b~~ **c** x", expected: "blockQuote: q [s|b] [b|c] x"),
    Case(typed: "``` m ~~b~~", expected: "monostyled: m ~~b~~"),

    // A paste at the start of a paragraph, which has to keep its style.
    Case(typed: "# [ab](a.dev) x", expected: "title: [l|ab] x"),
    Case(typed: "## **a *b* c** x", expected: "heading: a [bi|b] c x"),
    Case(typed: "### ~~a *b*~~ x", expected: "subheading: [s|a ][bis|b] x"),
    Case(typed: "## `a *b* c` x", expected: "heading: [h|a ][bih|b][h| c] x"),
    Case(typed: "[ab](a.dev)", expected: "heading: [l|ab] tail", paragraph: .heading, tail: " tail", undone: "[ab](a.dev tail"),
    Case(typed: "[ab](a.dev) x", expected: "bulletedList: [l|ab] x", paragraph: .bulletedList),
    Case(typed: "**a *b* c** x", expected: "dashedList: [b|a ][bi|b][b| c] x", paragraph: .dashedList),
    Case(typed: "[ab](a.dev) x", expected: "numberedList: [l|ab] x", paragraph: .numberedList),
    Case(typed: "> [ab](a.dev) x", expected: "blockQuote: [l|ab] x"),
    Case(typed: "> **a *b* c** x", expected: "blockQuote: [b|a ][bi|b][b| c] x"),
    Case(typed: "> q ~~a *b* c~~ x", expected: "blockQuote: q [s|a ][is|b][s| c] x"),
    Case(typed: "> q ~~a `b`~~ x", expected: "blockQuote: q [s|a ][sh|b] x"),
    Case(typed: "> ``` a `b` c", expected: "blockQuote: a `b` c"),
    Case(typed: "> [] todo ~~b~~", expected: "blockQuote: todo [s|b]"),
    Case(typed: "> [x] a", expected: "blockQuote: a"),
]

/// Typed right after coming back to Notes. Strikethrough is dimmed in the search field, and
/// may still be after that.
let afterReturning = Case(typed: "~~x~~ y", expected: "[s|x] y")

/// Typed without a pause between words, as far as Notes can keep up.
let sentences = [
    Case(typed: "say **bold** and *it* and `mark` end", expected: "say [b|bold] and [i|it] and [h|mark] end"),
    Case(typed: "a ~~b~~ [c](d.dev) **e** f", expected: "a [s|b] [l|c] [b|e] f"),
    Case(typed: "~~a *b* c~~ d [e *f*](g.dev) h", expected: "[s|a ][is|b][s| c] d [l|e ][il|f] h"),
    Case(typed: "> quoted **b** text", expected: "blockQuote: quoted [b|b] text"),
    Case(typed: "[x] done `h` x", expected: "checked: done [h|h] x"),
]

/// A conversion to time with content of any length.
struct Timing {
    let name: String
    let opening: String
    /// Typed key by key. The last character completes the Markdown.
    let closing: String
    /// As in `Case`, with % for the content.
    let expected: String
    /// How much longer than the content the text is in the end.
    var extra = 0
    /// In milliseconds, whatever the length. About twice what it takes on an M-series Mac.
    var limit = 100.0
}

let lengths = [10, 60, 200, 500]
let timings = [
    Timing(name: "bold", opening: "**", closing: "**", expected: "[b|%]"),
    Timing(name: "italic", opening: "*", closing: "*", expected: "[i|%]"),
    Timing(name: "strikethrough", opening: "~~", closing: "~~", expected: "[s|%]"),
    Timing(name: "highlight", opening: "`", closing: "`", expected: "[h|%]"),
    Timing(name: "link", opening: "[", closing: "](a.dev)", expected: "[l|%]"),
    Timing(name: "bold with italic", opening: "**", closing: " *in* y**", expected: "[b|% ][bi|in][b| y]", extra: 5),
    Timing(name: "strikethrough with italic", opening: "~~", closing: " *in* y~~", expected: "[s|% ][is|in][s| y]", extra: 5),
    Timing(name: "highlight with italic", opening: "`", closing: " *in* y`", expected: "[h|% ][ih|in][h| y]", extra: 5, limit: 200),
]
