import Testing
@testable import OvernotesCore

@Suite struct RecentTypings {
    private func typing(_ keys: [String?], every gap: Duration) -> (RecentTyping, SuspendingClock.Instant) {
        var recent = RecentTyping(), time = SuspendingClock.now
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
        #expect(recent.lastCharacter(at: now) == "c")
    }

    @Test func trustsTheLineOnceNotesHadTime() {
        let (recent, now) = typing(["\"", "a"], every: .milliseconds(300))
        let later = now + .milliseconds(300)
        #expect(recent.isReflected(in: "“", at: later))
        #expect(recent.lastCharacter(at: later) == nil)
    }

    /// What OpenKey sends for "tie6ng1": it deletes the syllable's end and types it
    /// again as one string.
    @Test func followsASyllableRewrittenByAnInputTool() {
        let deletions: [String?] = [nil, nil, nil]
        let (recent, now) = typing(["t", "i", "ê", "n", "g"] + deletions + ["ếng"], every: .milliseconds(5))
        #expect(!recent.isReflected(in: "*tiêng", at: now))
        #expect(!recent.isReflected(in: "*ti", at: now))
        #expect(recent.isReflected(in: "*tiếng", at: now))
    }

    @Test func doesNotTrustTheLineRightAfterADeletion() {
        let (recent, now) = typing(["a", nil], every: .milliseconds(5))
        #expect(!recent.isReflected(in: "a", at: now))
    }
}
