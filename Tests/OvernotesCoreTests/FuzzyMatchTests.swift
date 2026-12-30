import Testing
@testable import OvernotesCore

@Suite struct FuzzyMatching {
    private func match(_ query: String, in title: String) -> FuzzyMatch? {
        FuzzyMatch(FuzzyQuery(query), in: title)
    }

    private func ranked(_ query: String, _ titles: [String]) -> [String] {
        titles
            .compactMap { title in match(query, in: title).map { (title, $0.score) } }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    @Test func ignoresCaseDiacriticsAndSpaces() {
        #expect(match("ap eco", in: "Apple Ecosystem") != nil)
        #expect(match("ghi chu", in: "Ghi chú") != nil)
        #expect(match("da nang", in: "Đà Nẵng") != nil)
        #expect(match("xyz", in: "Todos") == nil)
    }

    @Test func prefersPrefixThenWordStart() {
        #expect(ranked("to", ["Photos", "How to", "Todos"]) == ["Todos", "How to", "Photos"])
    }

    @Test func reportsMatchedCharacters() {
        let title = "Apple Ecosystem"
        let match = match("ae", in: title)
        #expect(match?.matched.map { title[$0] } == ["A", "E"])
    }

    /// The part can be the first thing in the title, with nothing before it to look at.
    @Test(arguments: [
        ("💻", "👨‍💻 Work", "👨‍💻"), ("🔥", "❤️‍🔥 Ideas", "❤️‍🔥"), ("👧w", "👩‍👩‍👧 Weekend", "👩‍👩‍👧W"), ("💻", "My 👨‍💻", "👨‍💻"),
        ("\u{301}", "a\u{301}\u{303}", "a\u{301}\u{303}"), ("👍", "👍🏽 Done", "👍🏽"),
    ])
    func findsWholeCharactersByAPart(query: String, title: String, expected: String) {
        #expect(match(query, in: title).map { String($0.matched.map { title[$0] }) } == expected)
    }

    @Test func keepsRoomForTheRestOfTheQuery() {
        #expect(match("ab", in: "xab a") != nil)
    }

    @Test func emptyQueryMatchesEverything() {
        #expect(match("", in: "Anything")?.matched.isEmpty == true)
    }
}
