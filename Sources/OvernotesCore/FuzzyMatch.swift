import Foundation

/// What to look for, prepared once for all the titles and snippets of a search.
struct FuzzyQuery {
    /// Has its đ folded, like the text it is looked for in.
    fileprivate let text: String
    /// Without the spaces, as titles are matched.
    fileprivate let characters: Substring

    init(_ query: String) {
        text = query.withFoldableD
        characters = text.filter { !$0.isWhitespace }[...]
    }
}

/// Scores how well a query matches a title, for ranking Quick Open results.
struct FuzzyMatch {
    let score: Int
    /// The characters of the title that the query matched, for highlighting.
    let matched: [String.Index]

    /// Matches when every character of `query` appears in `title` in order,
    /// ignoring case and diacritics. Spaces in the query are skipped, so
    /// "ap eco" finds "Apple Ecosystem".
    init?(_ query: FuzzyQuery, in title: String) {
        let text = SearchedText(title)
        var rest = query.characters
        var score = 0
        var matched: [String.Index] = []
        var start = title.startIndex

        while let character = rest.popFirst() {
            guard let hit = Self.bestHit(for: character, before: rest, in: text, from: start) else { return nil }
            let continues = !matched.isEmpty && hit == start
            score += continues ? 8 : Self.startsWord(hit, in: title) ? 6 : 1
            if hit == title.startIndex { score += 4 }
            matched.append(hit)
            start = title.index(after: hit)
        }

        self.score = score * 100 - title.count
        self.matched = matched
    }

    /// Where `text` first contains `query`, ignoring case and diacritics.
    static func range(of query: FuzzyQuery, in text: String) -> Range<String.Index>? {
        SearchedText(text).range(of: query.text, from: text.startIndex)
    }

    /// Prefers continuing the current run, then the next word start, then the
    /// nearest occurrence. A preferred hit counts only if the rest of the query
    /// still fits behind it.
    private static func bestHit(
        for character: Character, before rest: Substring, in title: SearchedText, from start: String.Index
    ) -> String.Index? {
        var nearest: String.Index?
        var index = start
        while let range = title.range(of: String(character), from: index),
              fits(rest, in: title, from: range.upperBound) {
            if range.lowerBound == start || startsWord(range.lowerBound, in: title.text) { return range.lowerBound }
            nearest = nearest ?? range.lowerBound
            index = range.upperBound
        }
        return nearest
    }

    private static func fits(_ query: Substring, in title: SearchedText, from start: String.Index) -> Bool {
        var index = start
        for character in query {
            guard let range = title.range(of: String(character), from: index) else { return false }
            index = range.upperBound
        }
        return true
    }

    private static func startsWord(_ index: String.Index, in title: String) -> Bool {
        guard index > title.startIndex else { return true }
        let previous = title[title.index(before: index)]
        return !(previous.isLetter || previous.isNumber)
    }
}

/// Text to find things in, ignoring case and diacritics.
private struct SearchedText {
    let text: String
    /// Searched several times as fast as a `String`, with the same results in Latin scripts.
    /// Not in all others: it finds no Hindi syllable that has a vowel sign.
    private let folded: NSString

    init(_ text: String) {
        self.text = text
        let units = text.foldableD
        folded = NSString(characters: units, length: units.count)
    }

    /// Finds whole characters, also where `query` is only a part of one, such as 💻 in 👨‍💻.
    /// - Parameter query: has its đ folded as well.
    func range(of query: String, from start: String.Index) -> Range<String.Index>? {
        let start = start.utf16Offset(in: text)
        let found = folded.range(
            of: query, options: [.caseInsensitive, .diacriticInsensitive],
            range: NSRange(location: start, length: folded.length - start))
        guard found.length > 0 else { return nil }
        // The end of the character that a position is in.
        func end(at offset: Int) -> String.Index { text.index(after: String.Index(utf16Offset: offset, in: text)) }
        return text.index(before: end(at: found.lowerBound))..<end(at: found.upperBound - 1)
    }
}

extension String {
    /// The text with đ written as ď. To Unicode, đ is a letter of its own and not a d
    /// with a diacritic, so nobody would find it by typing d. ď takes up the same
    /// space, so positions in this text also fit the original.
    fileprivate var foldableD: [UInt16] { utf16.map { $0 == 0x0111 ? 0x010F : $0 == 0x0110 ? 0x010E : $0 } }
    fileprivate var withFoldableD: String { String(decoding: foldableD, as: UTF16.self) }
}
