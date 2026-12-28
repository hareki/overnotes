import Foundation

/// Scores how well a query matches a title, for ranking Quick Open results.
struct FuzzyMatch {
    let score: Int
    /// The characters of the title that the query matched, for highlighting.
    let matched: [String.Index]

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    /// Matches when every character of `query` appears in `title` in order,
    /// ignoring case and diacritics. Spaces in the query are skipped, so
    /// "ap eco" finds "Apple Ecosystem".
    init?(_ query: String, in title: String) {
        let title = title.withFoldableD
        var rest = query.withFoldableD.filter { !$0.isWhitespace }[...]
        var score = 0
        var matched: [String.Index] = []
        var start = title.startIndex

        while let character = rest.popFirst() {
            guard let hit = Self.bestHit(for: character, before: rest, in: title, from: start) else { return nil }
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
    static func range(of query: String, in text: String) -> Range<String.Index>? {
        text.withFoldableD.range(of: query.withFoldableD, options: options)
    }

    /// Prefers continuing the current run, then the next word start, then the
    /// nearest occurrence. A preferred hit counts only if the rest of the query
    /// still fits behind it.
    private static func bestHit(
        for character: Character, before rest: Substring, in title: String, from start: String.Index
    ) -> String.Index? {
        var nearest: String.Index?
        var index = start
        while let range = title.range(of: String(character), options: options, range: index..<title.endIndex),
              fits(rest, in: title[range.upperBound...]) {
            if range.lowerBound == start || startsWord(range.lowerBound, in: title) { return range.lowerBound }
            nearest = nearest ?? range.lowerBound
            index = range.upperBound
        }
        return nearest
    }

    private static func fits(_ query: Substring, in title: Substring) -> Bool {
        var index = title.startIndex
        for character in query {
            guard let range = title.range(of: String(character), options: options, range: index..<title.endIndex)
            else { return false }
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

extension String {
    /// The text with đ written as ď. To Unicode, đ is a letter of its own and not a d
    /// with a diacritic, so nobody would find it by typing d. ď takes up the same
    /// space, so indices into this text also fit the original.
    fileprivate var withFoldableD: String {
        String(decoding: utf16.map { $0 == 0x0111 ? 0x010F : $0 == 0x0110 ? 0x010E : $0 }, as: UTF16.self)
    }
}
