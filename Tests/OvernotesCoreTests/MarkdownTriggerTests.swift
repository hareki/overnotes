import Foundation
import Testing
@testable import OvernotesCore

/// Types `text` one character at a time and returns the first trigger with the
/// text it leaves behind.
private func firstTrigger(typing text: String) -> MarkdownTrigger? {
    var prefix = ""
    for character in text {
        if let trigger = MarkdownTrigger.completed(by: character, after: prefix) { return trigger }
        prefix.append(character)
    }
    return nil
}

private func content(of trigger: MarkdownTrigger?, in text: String) -> String? {
    guard case .inline(_, _, let content) = trigger else { return nil }
    return text.substring(utf16: content)
}

@Suite struct LineTriggers {
    @Test(arguments: [
        ("# ", MarkdownTrigger.paragraph(.title)),
        ("## ", .paragraph(.heading)),
        ("### ", .paragraph(.subheading)),
        ("[] ", .paragraph(.checklist)),
        ("[ ] ", .paragraph(.checklist)),
        ("[x] ", .checkedItem),
        ("``` ", .paragraph(.monostyled)),
        ("> ", .paragraph(.blockQuote)),
    ])
    func markerFollowedBySpace(text: String, trigger: MarkdownTrigger) {
        #expect(firstTrigger(typing: text) == trigger)
    }

    @Test(arguments: ["a # ", "#### ", "#", "[y] ", "--- ", "1 > "])
    func ignored(text: String) {
        #expect(firstTrigger(typing: text) == nil)
    }
}

@Suite struct InlineTriggers {
    @Test(arguments: [
        ("**bold**", InlineStyle.bold, "bold"),
        ("*italic*", .italic, "italic"),
        ("~~gone~~", .strikethrough, "gone"),
        ("`mark`", .highlight, "mark"),
        ("say `two words`", .highlight, "two words"),
        ("say **two words**", .bold, "two words"),
        ("đây là **chữ đậm**", .bold, "chữ đậm"),
        ("👩‍👩‍👧 *hi*", .italic, "hi"),
        ("**a** and *b*", .bold, "a"),
        ("*a *️⃣ b*", .italic, "a *️⃣ b"),
        ("❤️*a*", .italic, "a"),
    ])
    func delimiters(text: String, style: InlineStyle, kept: String) {
        let trigger = firstTrigger(typing: text)
        guard case .inline(let found, _, _) = trigger else {
            Issue.record("no trigger in \(text)")
            return
        }
        #expect(found == style)
        #expect(content(of: trigger, in: text) == kept)
    }

    @Test func sourceCoversEverythingTypedSoFar() {
        #expect(firstTrigger(typing: "a **b**") == .inline(.bold, source: 2..<6, content: 4..<5))
    }

    @Test(arguments: [
        "*️⃣ note*", "𝐚*b*",
        "2 * 3 * 4", "**", "****", "** a**", "**a **", "* a*", "a*b*", "==mark==", "~~~~", "x**y**",
        "(1+r)*(1+r)*P", "A[i]*B[j]*2", "``", "```", "```swift`", "` a`", "`a `",
    ])
    func ignored(text: String) {
        #expect(firstTrigger(typing: text) == nil)
    }
}

@Suite struct LinkTriggers {
    @Test(arguments: [
        ("[docs](https://a.dev/x)", "docs", "https://a.dev/x"),
        ("see [docs](a.dev)", "docs", "https://a.dev"),
        ("[api](a.dev:8080/x)", "api", "https://a.dev:8080/x"),
        ("[mail](mailto:a@b.co)", "mail", "mailto:a@b.co"),
        ("[tên](https://vi.dev)", "tên", "https://vi.dev"),
    ])
    func links(text: String, name: String, url: String) {
        let trigger = firstTrigger(typing: text)
        guard case .inline(.link(let found), _, _) = trigger else {
            Issue.record("no trigger in \(text)")
            return
        }
        #expect(found.absoluteString == url)
        #expect(content(of: trigger, in: text) == name)
    }

    @Test(arguments: ["[a](b)", "[](https://a.dev)", "f(x)", "[a] (https://a.dev)"])
    func ignored(text: String) {
        #expect(firstTrigger(typing: text) == nil)
    }
}

@Suite struct Candidates {
    @Test func spaceMattersOnlyAfterALineMarker() {
        #expect(MarkdownTrigger.canComplete(with: " ", after: "#"))
        #expect(MarkdownTrigger.canComplete(with: " ", after: "`"))
        #expect(!MarkdownTrigger.canComplete(with: " ", after: "t"))
        #expect(MarkdownTrigger.canComplete(with: " ", after: nil))
    }

    @Test func everyTriggerCompletesWithACandidate() {
        for text in ["# ", "### ", "[] ", "[x] ", "``` ", "> ", "**b**", "*i*", "~~s~~", "`h`", "[a](b.co)"] {
            #expect(MarkdownTrigger.canComplete(with: text.last!, after: text.dropLast().last), "\(text)")
        }
    }
}
