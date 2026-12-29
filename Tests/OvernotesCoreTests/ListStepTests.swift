import Testing
@testable import OvernotesCore

@Suite struct ListSteps {
    @Test func goesOnAtTheOtherEnd() {
        #expect(ListStep.next.positions(from: 1, count: 4) == [2, 3, 0, 1])
        #expect(ListStep.previous.positions(from: 1, count: 4) == [0, 3, 2, 1])
        #expect(ListStep.next.positions(from: 0, count: 1) == [0])
    }

    @Test func comesInFromOutside() {
        #expect(ListStep.next.positions(from: nil, count: 3) == [0, 1, 2])
        #expect(ListStep.previous.positions(from: nil, count: 3) == [2, 1, 0])
        #expect(ListStep.next.positions(from: nil, count: 0) == [])
    }
}
