import AppKit
import OvernotesCore

/// Types Markdown into Notes and checks what the installed Overnotes makes of it, how fast,
/// and whether the toolbar stays in place. `scripts/live-test.sh` runs it.
@main
@MainActor
struct LiveTest {
    private let note: ScratchNote
    private var failures = 0

    static func main() async {
        let parts = CommandLine.arguments.dropFirst()
        do {
            var test = LiveTest(note: try await ScratchNote())
            let clipboard = contentsOfClipboard()
            if parts.isEmpty || parts.contains("styles") { try test.checkStyles() }
            if parts.isEmpty || parts.contains("typing") { try test.checkFastTyping() }
            if parts.isEmpty || parts.contains("speed") { try test.checkSpeed() }
            if parts.isEmpty || parts.contains("toolbar") { try test.checkToolbar() }
            test.report(contentsOfClipboard() == clipboard, "the clipboard is as it was")
            try test.note.close()
            print(test.failures == 0 ? "All passed" : "\(test.failures) failed")
            exit(test.failures == 0 ? 0 : 1)
        } catch {
            print("Stopped: \((error as? Interruption)?.reason ?? "\(error)")")
            exit(2)
        }
    }

    private mutating func checkStyles() throws {
        for fromSearchField in [true, false, true] {
            try note.leaveAndReturn(fromSearchField: fromSearchField)
            _ = try type(afterReturning, every: 30)
        }
        for example in cases {
            let start = try type(example, every: 30)
            if let undone = example.undone {
                note.undo()
                ScratchNote.wait(200)
                let text = String(decoding: note.text.utf16.dropFirst(start), as: UTF16.self)
                report(text == undone, "\(example.typed), then Undo", got: text)
            }
        }
    }

    private mutating func checkFastTyping() throws {
        for milliseconds in [14, 40] {
            for sentence in sentences { _ = try type(sentence, every: milliseconds) }
        }
    }

    /// Returns where the paragraph starts.
    private mutating func type(_ example: Case, every milliseconds: Int) throws -> Int {
        let start = try note.startParagraph(example.paragraph, tail: example.tail)
        try note.type(example.typed, every: milliseconds)
        var result = ""
        for _ in 0..<20 where result != example.expected {
            ScratchNote.wait(50)
            result = note.describe(from: start)
        }
        try note.check()
        report(result == example.expected, "\(example.typed), a key every \(milliseconds) ms", got: result)
        return start
    }

    private mutating func checkSpeed() throws {
        for timing in timings {
            let medians = try lengths.map { length in
                let times = try (0..<3).map { _ in try time(timing, length: length) }.sorted()
                return times[2].isFinite ? times[1] : .infinity
            }
            let summary = zip(lengths, medians).map { "\($0): \($1.isFinite ? "\(Int($1)) ms" : "went wrong")" }.joined(separator: ", ")
            report(medians.allSatisfy { $0 <= timing.limit }, "\(timing.name) within \(Int(timing.limit)) ms at any length", got: summary)
        }
    }

    /// Milliseconds from the key press that completes the Markdown to the finished edit, or
    /// infinity if that does not come or is not as expected.
    private func time(_ timing: Timing, length: Int) throws -> Double {
        let content = String(repeating: "lorem ipsum dolor sit amet ", count: length / 27 + 1).prefix(length - 1) + "x"
        let start = try note.startParagraph(.body)
        note.insert(timing.opening + content)
        ScratchNote.wait(100)
        try note.type(String(timing.closing.dropLast()), every: 14)
        ScratchNote.wait(300)
        try note.check()

        let end = start + length + timing.extra, clock = ContinuousClock(), pressed = clock.now
        try note.type(String(timing.closing.last!), every: 0)
        while note.caret != end || note.length != end {
            guard clock.now - pressed < .seconds(2) else { return .infinity }
        }
        let elapsed = clock.now - pressed
        // Overnotes has to see for itself that the edit is done before the caret moves on.
        ScratchNote.wait(100)
        let isRight = note.describe(from: start) == timing.expected.replacing("%", with: content)
        return isRight ? elapsed / .milliseconds(1) : .infinity
    }

    /// Commands change how wide the text is and where it starts, each in its own way.
    private mutating func checkToolbar() throws {
        let start = try note.startParagraph(.body)
        note.insert(String(repeating: "lorem ipsum dolor sit amet ", count: 12))
        note.select(start + 20..<start + 200)
        ScratchNote.wait(600)
        try note.check()
        let place = note.toolbarFrame
        report(place != nil, "the toolbar shows for selected text", got: place.map { "\($0)" } ?? "")
        guard let place else { return }
        for command in [NotesCommand.bold, .title, .checklist, .body] {
            note.perform(command)
            ScratchNote.wait(600)
            try note.check()
            let frame = note.toolbarFrame
            report(frame == place, "the toolbar stays in place after \(command)", got: frame.map { "\($0)" } ?? "gone")
        }
        note.select(start..<start + 60)
        ScratchNote.wait(600)
        try note.check()
        report(note.toolbarFrame != nil && note.toolbarFrame != place, "the toolbar follows another selection")
    }

    private mutating func report(_ passed: Bool, _ name: String, got result: String = "") {
        if !passed { failures += 1 }
        print(passed ? "pass" : "FAIL", name, result.isEmpty ? "" : "=> \(result)")
    }

    private static func contentsOfClipboard() -> [[NSPasteboard.PasteboardType: Data]] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            // Overnotes marks what it puts back, so that clipboard managers skip it.
            item.types.filter { $0.rawValue != "org.nspasteboard.TransientType" }
                .reduce(into: [:]) { $0[$1] = item.data(forType: $1) }
        }
    }
}
