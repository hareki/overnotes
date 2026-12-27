import Testing
@testable import OvernotesCore

@Suite struct RecentTypings {
    private func typing(_ keys: [Character?], every gap: Duration) -> (RecentTyping, Duration) {
        var recent = RecentTyping(), time: Duration = .seconds(10)
        for key in keys {
            time += gap
            recent.record(key, at: time)
        }
        return (recent, time)
    }

    @Test func waitsForKeysStillOnTheirWay() {
        let (recent, now) = typing(["a", "b", "c"], every: .milliseconds(5))
        #expect(!recent.isReflected(in: "xab", at: now))
        #expect(recent.isReflected(in: "xabc", at: now))
    }

    @Test func forgetsKeysNotesHasHadTimeFor() {
        let (recent, now) = typing(["\"", "a"], every: .milliseconds(300))
        #expect(recent.isReflected(in: "“a", at: now))
        #expect(recent.isReflected(in: "“", at: now + .milliseconds(300)))
    }

    @Test func editingKeysStartOver() {
        let (recent, now) = typing(["d", "d", nil, "đ"], every: .milliseconds(5))
        #expect(recent.isReflected(in: "đ", at: now))
    }
}
