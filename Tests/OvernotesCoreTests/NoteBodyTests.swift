import Foundation
import Testing
@testable import OvernotesCore

@Suite struct NoteBodies {
    /// Made-up text that went through the encoder Notes itself uses.
    private static let encodedByNotes = """
        H4sIAAAAAAAAE+NgEDrMxcEgwCC1h0voKGNwZV5JRmpJZrJCSWZJTqrCh/kzGrgcFTJSE1My89KBrOLSJBinICcxM08hKT8nRSGz
        JDEHqCcpvyRDoTQvJbVIobikKDM7VSEjxwCIDYHYCIiNgdgEiE2B2EwhJzMvmys5PyUVxEpVMERiG3EVluaXpKZwJZXm5KSWcKUk
        Fmdw5ZXmJqUWcaXkAxVklqTmcuUXpOZBWO/37+EqSk0pLi1Iy88rkRLgYgF5CegpMK3BKCUIFGEEihxklAIzNJikxLg4gJL/gYAf
        qBDOVpLlkuYSUMg4pNjs6yq47nvA1J/OQsZCzBwHGYWYOBi1JDiEhUQ4GLwEFrtESsl5OfXN42zcZsbUNx0owwWUYfQS4Mmx6LCJ
        cr+3vSpVqv3NncNAGV6gDJOXwKPwKQ7TJvk+7U7onhbq8q5NS4yDTUjIS+D9trIN67i9pvdwiC1Wm/btA1AHC0icWS/owZ6rTlLT
        WzZ8/b3jyG8NRqAORpBM0vUFn+dtcnw+W3KKzp7iFbeBOsAmiaur++b4en5cobFQJP/30acaTDAdaxfsXrnM2qV5YnCDxSnG5hSY
        HWIyz26aPfYUmfDqwo7Xih1NGswwHRejnm7Xu+L8qs1+c1XEVolEoA5WkPhv7ZZTm/h8TPpyOD7M6D7iaAB3lc3BUzPOP3a4MNNA
        tDSxkP0PzFUcm+daKlQ6+sw0sl7795xNkQVch7XZpY5ud4eqlumtbBnmJ9/CXPV9Wbnd4S9+rfM0Fdl8/t+sL2CAyVwL1dRMZfQo
        6Nq39GJYzfmtBYwwGdHDO02r5nn69tRZTLpeuuNoARNMZskXV8lLXzx2bD1Tt/xPpsGKAmaYzKwbhhF3rvocmuV3ftFZHpGAAha4
        CwqUQ7i2eWyY2ce+b5omb3QBK0zG7/7+Gidrx67pTxYXh9yc+ruATcsQIvMgw/VR0QK/iRMan4Sd8z6g4SWZUVJSUGylr59akZhb
        kJOql5yfq59on2SbDAuABqOG8MhE/z+z3pw+tuI0awXQEglgYmHxEui4+W9C/nv/3w2CDI9FZHWfAGXYhUQcgAnsc534vvJjvkbT
        KvU0Z3lbMENkOFK8BM59e61kpe3aMpuBz+IXz5wl4CgT4Uj1ErDMi/vSFeMQMWmLWXeezQRbLRmgHgmONAUmC1YvgfNM9jwXOhzM
        ep+/bmk5nfdRSw+YmLU40rVEuAQYBJWMXULTyjtmrtp95u67/wJAFzyomzM3mtehp0sorO90lsZSZPWmEmtjLq9z3TKn7v0PWX7u
        RwLAzLLukpOo7QW/85sPFYWuO3uiW8sR4vvZyvNbFB+5vN9/PbdUb2mNcpIml0BwpF+Ih2uIp7OuY0iIrqeLkCgw0PQSC0DBlwcs
        FYr1ShKTclJhAWguOqNTNsvtbPff1eXNN+tfaelwMIPEX3w5/H6To8f5hfc6wi5eYJoRJMLLwNBgL8oABLIgQhXEBQYQWPV+jtpz
        L4Id1WaXfTG6a8BQ4MAINAccpxvL1ifOEPKNb7lRLbBIcqaAlAgXr29qXk6+blBqemlOYhHQxAmOAForql1IBQAA
        """

    private typealias Style = NoteBody.Paragraph.Style

    @Test func readsWhatNotesWrites() throws {
        let data = try #require(Data(base64Encoded: Self.encodedByNotes, options: .ignoreUnknownCharacters))
        let body = try NoteBody(compressed: data)
        #expect(body.paragraphs.map(\.style) == [
            .title, .heading, .subheading, .body, .monostyled, .body,
            .bulleted, .dashed, .numbered, .checklist, .checklist, .body, .body,
        ])
        #expect(body.paragraphs.map(\.text) == [
            "Synthetic title 😀", "A heading", "A subheading",
            "plain bold italic both under strike hl0 hl1 hl2 hl3 hl4 hl5 hl6 link",
            "code line 1\ncode line 2", "quoted",
            "bullet", "dash", "number", "done item", "open item", "", "redsupfont",
        ])

        let inline = body.paragraphs[3].spans.map(\.run)
        #expect(inline.filter(\.bold).map(\.text) == ["bold", "both"])
        #expect(inline.filter(\.italic).map(\.text) == ["italic", "both"])
        #expect(inline.filter(\.underline).map(\.text) == ["under"])
        #expect(inline.filter(\.strikethrough).map(\.text) == ["strike"])
        #expect(inline.compactMap(\.highlight) == [.purple, .pink, .orange, .mint, .blue])
        #expect(inline.last?.link == URL(string: "https://example.com/a?b=c"))

        #expect(body.paragraphs.map(\.isQuote).firstIndex(of: true) == 5)
        #expect(body.paragraphs[8].number == 5)
        #expect(body.paragraphs[8].indent == 2)
        #expect(body.paragraphs[9].isChecked)
        #expect(!body.paragraphs[10].isChecked)
        #expect(body.paragraphs[11].attachments == ["com.apple.notes.table"])
        #expect(body.paragraphs[12].spans.first?.tint == .rgb(red: 1, green: 0, blue: 0))
    }

    @Test func countsNumbersPerLevel() throws {
        let items: [(Style, UInt64)] = [
            (.numbered, 0), (.numbered, 0), (.numbered, 1), (.numbered, 1), (.numbered, 0), (.numbered, 1),
            (.bulleted, 0), (.numbered, 0), (.body, 0), (.numbered, 0),
        ]
        let body = try NoteBody(items.map { Run("item\n", $0.0, indent: $0.1) })
        #expect(body.paragraphs.map(\.number) == [1, 2, 1, 2, 3, 1, nil, 1, nil, 1])
    }

    @Test func splitsRunsAtLineBreaks() throws {
        let body = try NoteBody([
            Run("one\n\ntwo", .body), Run(" three\n", .body), Run("\n", .heading), Run("four", .body),
        ])
        #expect(body.paragraphs.map(\.text) == ["one", "", "two three", "", "four"])
        #expect(body.paragraphs.map(\.style) == [.body, .body, .body, .heading, .body])
    }

    @Test func showsInlineTextsInPlace() throws {
        let runs = [
            Run("Trip ", .body),
            Run("\u{FFFC}", .body, attachment: ("tag", "com.apple.notes.inlinetextattachment.hashtag")),
            Run("\u{FFFC}", .body, attachment: ("sum", "com.apple.notes.inlinetextattachment.calculateresult")),
            Run("\n", .body),
            Run("\u{FFFC}\n", .body, attachment: ("line", NoteBody.divider)),
        ]
        let body = try NoteBody(runs, inlineTexts: ["tag": "#travel"])
        #expect(body.paragraphs.map(\.text) == ["Trip #travel", ""])
        #expect(body.paragraphs[0].spans.last?.tint == .accent)
        #expect(body.paragraphs.map(\.attachments) == [[], [NoteBody.divider]])
    }

    @Test func rejectsDamagedData() throws {
        let intact = Run.compress([Run("text", .body)])
        #expect(throws: (any Error).self) { try NoteBody(compressed: Data()) }
        #expect(throws: (any Error).self) { try NoteBody(compressed: Data(repeating: 9, count: 64)) }
        #expect(throws: (any Error).self) { try NoteBody(compressed: intact.prefix(intact.count - 12)) }
        #expect(throws: (any Error).self) { try NoteBody(compressed: Run.gzip(Data([0x12, 0x7f, 1]))) }
    }
}

/// One run of a made-up note body.
struct Run {
    let text: String
    let style: NoteBody.Paragraph.Style
    let indent: UInt64
    let attachment: (identifier: String, type: String)?

    init(
        _ text: String, _ style: NoteBody.Paragraph.Style, indent: UInt64 = 0,
        attachment: (identifier: String, type: String)? = nil
    ) {
        self.text = text
        self.style = style
        self.indent = indent
        self.attachment = attachment
    }

    static func compress(_ runs: [Run]) -> Data {
        document(message { string in
            string.write(Data(runs.map(\.text).joined().utf8), field: 2)
            for run in runs { string.write(run.encoded, field: 5) }
        })
    }

    /// Wraps text and its runs up the way Notes stores a note.
    static func document(_ string: Data) -> Data {
        gzip(message { document in
            document.write(message { $0.write(string, field: 3) }, field: 2)
        })
    }

    static func gzip(_ data: Data) -> Data {
        let stream = try! (data as NSData).compressed(using: .zlib) as Data
        return Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0x13]) + stream + Data(count: 8)
    }

    private var encoded: Data {
        Self.message { run in
            run.write(UInt64(text.utf16.count), field: 1)
            run.write(Self.message { paragraph in
                paragraph.write(style.rawValue, field: 1)
                paragraph.write(indent, field: 4)
            }, field: 2)
            guard let attachment else { return }
            run.write(Self.message { info in
                info.write(Data(attachment.identifier.utf8), field: 1)
                info.write(Data(attachment.type.utf8), field: 2)
            }, field: 12)
        }
    }

    private static func message(_ write: (inout ProtobufWriter) -> Void) -> Data {
        var writer = ProtobufWriter()
        write(&writer)
        return writer.data
    }
}

extension NoteBody {
    fileprivate init(_ runs: [Run], inlineTexts: [String: String] = [:]) throws {
        try self.init(compressed: Run.compress(runs), inlineTexts: inlineTexts)
    }
}

extension NoteBody.Paragraph {
    var text: String { spans.map(\.run.text).joined() }
}
