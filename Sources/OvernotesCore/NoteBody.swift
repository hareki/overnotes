import Foundation

/// The rich text of a note, decoded from the way Notes stores it: a gzipped
/// protobuf with one long string and the runs of formatting that cover it.
public struct NoteBody: Equatable, Sendable {
    public struct Paragraph: Equatable, Sendable {
        /// Raw values are the ones Notes stores.
        public enum Style: UInt64, Sendable {
            case title = 0, heading, subheading, body, monostyled
            case bulleted = 100, dashed, numbered, checklist

            /// The size of the text at Notes' default zoom, in points.
            public var fontSize: Double {
                switch self {
                case .title: 20
                case .heading: 16
                case .subheading, .body, .bulleted, .dashed, .numbered, .checklist: 13
                case .monostyled: 12
                }
            }

            fileprivate var isHeading: Bool { [.title, .heading, .subheading].contains(self) }
        }
        public enum Alignment: UInt64, Sendable { case natural, center, right, justified }

        public let style: Style
        public let alignment: Alignment
        public let indent: Int
        /// How many block quotes the paragraph is in.
        public let quoteLevel: Int
        public let isChecked: Bool
        /// The number a numbered list shows in front of this paragraph.
        public let number: Int?
        public fileprivate(set) var spans: [Span] = []
        /// The type identifiers of images, tables, drawings and other files.
        public fileprivate(set) var attachments: [String] = []
        /// Whether a monostyled block goes on from the paragraph before or in the one after.
        public fileprivate(set) var joinsPrevious = false, joinsNext = false
    }

    public struct Span: Equatable, Sendable {
        /// Hashtags and mentions, or links to other notes. Notes keeps them as attachments.
        public enum Reference: Sendable { case tag, note }

        public var run: StyledRun
        public var reference: Reference?
    }

    struct Unreadable: Error {}

    /// The attachment type of a horizontal line.
    public static let divider = inlineTypes + "dividerline"
    fileprivate static let noteLink = inlineTypes + "link"
    fileprivate static let inlineTypes = "com.apple.notes.inlinetextattachment."

    /// After how many lines a monostyled block goes on in another paragraph. A view draws a
    /// paragraph as a whole, however little of it is in sight, and that takes over 100 MB for
    /// thousands of lines.
    static let longestBlock = 40

    /// Consecutive monostyled lines are one paragraph, because Notes draws them as
    /// one block. A long block is several paragraphs that join.
    public private(set) var paragraphs: [Paragraph] = []

    /// - Parameter inlineTexts: What to show for hashtags, mentions and links to
    ///   other notes, by attachment identifier.
    init(compressed data: Data, inlineTexts: [String: String] = [:]) throws {
        let document = try ProtobufMessage(Self.inflate(data)[...])
        guard let string = try document.message(2)?.message(3), let text = string.string(2)?.utf16
        else { throw Unreadable() }

        var list = ListCounter()
        var line: [(text: String, run: ProtobufMessage)] = []
        func endLine(styledBy run: ProtobufMessage) throws {
            var paragraph = try Paragraph(run.message(2), in: &list)
            for (text, run) in line { try paragraph.append(text, from: run, inlineTexts: inlineTexts) }
            append(paragraph)
            line = []
        }

        var start = text.startIndex
        for run in try string.messages(5) {
            guard let length = run.integer(1).flatMap(Int.init(exactly:)),
                  let end = text.index(start, offsetBy: length, limitedBy: text.endIndex)
            else { throw Unreadable() }

            let pieces = text[start..<end].split(separator: 0x0A, omittingEmptySubsequences: false)
            for (index, piece) in pieces.enumerated() {
                // Merging edits from two devices can leave a line with several paragraph styles.
                // Notes goes by the one of the line break.
                if index > 0 { try endLine(styledBy: run) }
                if !piece.isEmpty { line.append((String(decoding: piece, as: UTF16.self), run)) }
            }
            start = end
        }
        // The last line has no line break, and Notes goes by its first run.
        if let first = line.first { try endLine(styledBy: first.run) }
    }

    private mutating func append(_ paragraph: Paragraph) {
        guard let last = paragraphs.last, last.style == .monostyled, paragraph.style == .monostyled,
              last.quoteLevel == paragraph.quoteLevel
        else { return paragraphs.append(paragraph) }
        let lineBreaks = last.spans.count { $0.run.text == "\n" }
        // Not after an empty line, because SwiftUI gives those at the end of a text another height.
        if lineBreaks >= Self.longestBlock - 1, last.spans.last?.run.text != "\n" {
            var next = paragraph
            next.joinsPrevious = true
            paragraphs[paragraphs.count - 1].joinsNext = true
            return paragraphs.append(next)
        }
        paragraphs[paragraphs.count - 1].spans += [Span(run: StyledRun("\n"))] + paragraph.spans
        paragraphs[paragraphs.count - 1].attachments += paragraph.attachments
    }

    /// Notes writes the shortest gzip header there is, 10 bytes, and ends with 8
    /// bytes of checksum and size. What Foundation calls zlib is the bare stream
    /// in between.
    private static func inflate(_ data: Data) throws -> [UInt8] {
        guard data.count > 18, data.starts(with: [0x1f, 0x8b, 8, 0]) else { throw Unreadable() }
        let stream = Data(data.dropFirst(10).dropLast(8)) as NSData
        return try [UInt8](stream.decompressed(using: .zlib) as Data)
    }
}

extension NoteBody.Paragraph {
    fileprivate init(_ message: ProtobufMessage?, in list: inout ListCounter) throws {
        style = message?.integer(1).flatMap(Style.init) ?? .body
        alignment = message?.integer(2).flatMap(Alignment.init) ?? .natural
        isChecked = try message?.message(5)?.integer(2) == 1
        quoteLevel = Int(min(message?.integer(8) ?? 0, 16))
        // A list item that becomes a heading or code keeps its indent, but Notes shows it only
        // for a heading in a quote.
        let showsIndent = style.isHeading ? quoteLevel > 0 : style != .monostyled
        indent = showsIndent ? Int(min(message?.integer(4) ?? 0, 16)) : 0
        number = list.number(for: style, indent: indent, first: message?.integer(7).flatMap(Int.init(exactly:)))
    }

    fileprivate mutating func append(
        _ text: String, from run: ProtobufMessage, inlineTexts: [String: String]
    ) throws {
        guard let attachment = try run.message(12) else {
            return spans.append(try NoteBody.Span(text, styledBy: run, in: style))
        }
        let type = attachment.string(2) ?? ""
        if let text = attachment.string(1).flatMap({ inlineTexts[$0] }) {
            var span = try NoteBody.Span(text, styledBy: run, in: style)
            span.reference = type == NoteBody.noteLink ? .note : .tag
            spans.append(span)
        } else if type == NoteBody.divider || !type.hasPrefix(NoteBody.inlineTypes) {
            attachments.append(type)
        }
    }
}

extension NoteBody.Span {
    fileprivate init(
        _ text: String, styledBy message: ProtobufMessage, in style: NoteBody.Paragraph.Style
    ) throws {
        run = StyledRun(text)
        let font = try message.message(3)
        // Names of system fonts start with a dot, and a size of 0 stands for none.
        run.fontName = font?.string(1).flatMap { $0.isEmpty || $0.hasPrefix(".") ? nil : $0 }
        run.fontSize = font?.float(2).flatMap { $0 > 0 ? $0 : nil }
        // Titles and headings are bold unless the text says otherwise or has its own font.
        let isBoldByDefault = font == nil && style.isHeading
        let emphasis = message.integer(5) ?? (isBoldByDefault ? 1 : 0)
        run.bold = emphasis & 1 != 0
        run.italic = emphasis & 2 != 0
        run.underline = message.integer(6) ?? 0 != 0
        run.strikethrough = message.integer(7) ?? 0 != 0
        run.superscript = Int(Int64(bitPattern: message.integer(8) ?? 0))
        run.link = message.string(9).flatMap(URL.init(string:))
        run.highlight = message.integer(14).flatMap(StyledRun.Highlight.init)
        run.tint = try message.message(10).map {
            StyledRun.Tint(red: $0.float(1) ?? 0, green: $0.float(2) ?? 0, blue: $0.float(3) ?? 0)
        }
    }
}

/// Numbers list items per level of indentation. A deeper list starts over under
/// each item, and anything but a list item ends them all.
private struct ListCounter {
    private var counts: [Int?] = []

    mutating func number(for style: NoteBody.Paragraph.Style, indent: Int, first: Int?) -> Int? {
        switch style {
        case .title, .heading, .subheading, .body, .monostyled:
            counts = []
            return nil
        case .bulleted, .dashed, .numbered, .checklist:
            let parents = counts.prefix(indent)
            let previous = counts.dropFirst(indent).first ?? nil
            let number = style == .numbered ? previous.map { $0 + 1 } ?? first ?? 1 : nil
            counts = parents + Array(repeating: nil, count: indent - parents.count) + [number]
            return number
        }
    }
}

/// The fields of one protobuf message.
private struct ProtobufMessage {
    private enum Value { case integer(UInt64), float(Float), bytes(ArraySlice<UInt8>) }
    private var fields: [(number: UInt64, value: Value)] = []

    init(_ bytes: ArraySlice<UInt8>) throws {
        var rest = bytes
        while !rest.isEmpty {
            let key = try rest.popVarint()
            let number = key >> 3
            switch key & 7 {
            case 0: fields.append((number, .integer(try rest.popVarint())))
            case 1: _ = try rest.pop(8)
            case 2: fields.append((number, .bytes(try rest.pop(rest.popVarint()))))
            case 5:
                let bits = try rest.pop(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
                fields.append((number, .float(Float(bitPattern: bits))))
            default: throw NoteBody.Unreadable()
            }
        }
    }

    func integer(_ number: UInt64) -> UInt64? {
        if case .integer(let value) = value(number) { value } else { nil }
    }

    func float(_ number: UInt64) -> Double? {
        if case .float(let value) = value(number) { Double(value) } else { nil }
    }

    func string(_ number: UInt64) -> String? {
        if case .bytes(let bytes) = value(number) { String(decoding: bytes, as: UTF8.self) } else { nil }
    }

    func message(_ number: UInt64) throws -> ProtobufMessage? {
        if case .bytes(let bytes) = value(number) { try ProtobufMessage(bytes) } else { nil }
    }

    func messages(_ number: UInt64) throws -> [ProtobufMessage] {
        try fields.compactMap { field in
            if field.number == number, case .bytes(let bytes) = field.value { try ProtobufMessage(bytes) } else { nil }
        }
    }

    /// When a field appears more than once, the last one counts.
    private func value(_ number: UInt64) -> Value? {
        fields.last { $0.number == number }?.value
    }
}

extension ArraySlice<UInt8> {
    fileprivate mutating func popVarint() throws -> UInt64 {
        var value: UInt64 = 0
        for shift in stride(from: 0, to: 64, by: 7) {
            guard let byte = popFirst() else { break }
            value |= UInt64(byte & 0x7f) << UInt64(shift)
            if byte & 0x80 == 0 { return value }
        }
        throw NoteBody.Unreadable()
    }

    fileprivate mutating func pop(_ count: UInt64) throws -> Self {
        guard count <= UInt64(self.count) else { throw NoteBody.Unreadable() }
        defer { removeFirst(Int(count)) }
        return prefix(Int(count))
    }
}
