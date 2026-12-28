import Testing
@testable import OvernotesCore

@Suite struct FuzzyMatching {
    private func ranked(_ query: String, _ titles: [String]) -> [String] {
        titles
            .compactMap { title in FuzzyMatch(query, in: title).map { (title, $0.score) } }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    @Test func ignoresCaseDiacriticsAndSpaces() {
        #expect(FuzzyMatch("ap eco", in: "Apple Ecosystem") != nil)
        #expect(FuzzyMatch("ghi chu", in: "Ghi chú") != nil)
        #expect(FuzzyMatch("da nang", in: "Đà Nẵng") != nil)
        #expect(FuzzyMatch("xyz", in: "Todos") == nil)
    }

    @Test func prefersPrefixThenWordStart() {
        #expect(ranked("to", ["Photos", "How to", "Todos"]) == ["Todos", "How to", "Photos"])
    }

    @Test func reportsMatchedCharacters() {
        let title = "Apple Ecosystem"
        let match = FuzzyMatch("ae", in: title)
        #expect(match?.matched.map { title[$0] } == ["A", "E"])
    }

    @Test func keepsRoomForTheRestOfTheQuery() {
        #expect(FuzzyMatch("ab", in: "xab a") != nil)
    }

    @Test func emptyQueryMatchesEverything() {
        #expect(FuzzyMatch("", in: "Anything")?.matched.isEmpty == true)
    }
}
