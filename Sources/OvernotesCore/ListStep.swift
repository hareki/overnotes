/// A step through a list that goes on at the other end.
public enum ListStep: Int, Sendable {
    case previous = -1
    case next = 1

    /// All positions in the order that repeated steps reach them, so `start` comes last.
    /// - Parameter start: Nil to come in from outside the list.
    public func positions(from start: Int?, count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let start = start ?? (self == .next ? -1 : count)
        return (1...count).map { (start + $0 * rawValue + count) % count }
    }
}
