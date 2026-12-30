import Foundation

/// A stretch of text with the inline styles Notes can give it.
public struct StyledRun: Equatable, Sendable {
    public var text: String
    public var bold = false
    public var italic = false
    public var underline = false
    public var strikethrough = false
    public var highlight: Highlight?
    public var link: URL?
    /// Whether there is a link, but Notes did not tell where it leads.
    public var hasUnknownLink = false
    public var tint: Tint?
    /// A font picked by hand. What is nil comes from the style of the paragraph.
    public var fontName: String?
    public var fontSize: Double?
    /// 1 for superscript, -1 for subscript, and further from 0 for one inside another.
    public var superscript = 0

    /// How large superscript and subscript are, compared with the text around them.
    public var fontScale: Double { Self.fontScale(superscript: superscript) }

    static func fontScale(superscript: Int) -> Double { superscript == 0 ? 1 : 0.83 }

    public enum Highlight: UInt64, Sendable { case purple = 1, pink, orange, mint, blue }
    /// A color picked by hand.
    public struct Tint: Equatable, Sendable {
        public let red, green, blue: Double

        public var isGray: Bool { max(red, green, blue) - min(red, green, blue) <= 0.1 }
    }

    init(_ text: String) { self.text = text }
}

/// Styled text the way Notes puts its own on the pasteboard, so that one paste carries
/// exact native formatting.
public struct NotesRichText: Equatable, Sendable {
    public static let pasteboardType = "com.apple.notes.richtext"

    /// The paragraph that text comes as. In the last line of a note, it takes the place of
    /// the one that the text is pasted at the start of, so it has all that Notes tells of that.
    /// Not the indent of body text, which it keeps to itself.
    struct Paragraph: Equatable, Sendable {
        let style: NoteBody.Paragraph.Style
        var alignment = NoteBody.Paragraph.Alignment.natural
        /// Whether it is a checklist item that is checked off.
        var isChecked = false
    }

    let runs: [StyledRun]
    /// Nil for text that joins the paragraph it is pasted into. At the start of the last line
    /// of a note, that would turn it into body text.
    var paragraph: Paragraph?

    public var text: String { runs.map(\.text).joined() }

    /// A keyed archive of Notes' private `ICNotePasteboardData`, which wraps the protobuf that
    /// Notes also uses for note bodies.
    public var archive: Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.setClassName("ICNotePasteboardData", for: PasteboardData.self)
        archiver.encode(PasteboardData(encoded), forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    var encoded: Data {
        var string = ProtobufWriter()
        string.write(Data(text.utf8), field: 2)
        for run in runs { string.write(encode(run), field: 5) }
        return string.data
    }

    private func encode(_ run: StyledRun) -> Data {
        var writer = ProtobufWriter()
        writer.write(UInt64(run.text.utf16.count), field: 1)
        if let paragraph { writer.write(encode(paragraph), field: 2) }
        if run.fontName != nil || run.fontSize != nil {
            var font = ProtobufWriter()
            if let name = run.fontName { font.write(Data(name.utf8), field: 1) }
            if let size = run.fontSize { font.write(float: Float(size), field: 2) }
            writer.write(font.data, field: 3)
        }
        let emphasis: UInt64 = (run.bold ? 1 : 0) | (run.italic ? 2 : 0)
        if emphasis != 0 { writer.write(emphasis, field: 5) }
        if run.underline { writer.write(1, field: 6) }
        if run.strikethrough { writer.write(1, field: 7) }
        if run.superscript != 0 { writer.write(UInt64(bitPattern: Int64(run.superscript)), field: 8) }
        if let link = run.link { writer.write(Data(link.absoluteString.utf8), field: 9) }
        if let tint = run.tint {
            var color = ProtobufWriter()
            for (index, part) in [tint.red, tint.green, tint.blue, 1].enumerated() {
                color.write(float: Float(part), field: UInt64(index + 1))
            }
            writer.write(color.data, field: 10)
        }
        if let highlight = run.highlight { writer.write(highlight.rawValue, field: 14) }
        return writer.data
    }

    private func encode(_ paragraph: Paragraph) -> Data {
        var writer = ProtobufWriter()
        writer.write(paragraph.style.rawValue, field: 1)
        if paragraph.alignment != .natural { writer.write(paragraph.alignment.rawValue, field: 2) }
        guard paragraph.isChecked else { return writer.data }

        var todo = ProtobufWriter()
        todo.write(Self.uuid(), field: 1)
        todo.write(1, field: 2)
        writer.write(1, field: 3)
        writer.write(todo.data, field: 5)
        writer.write(Self.uuid(), field: 9)
        return writer.data
    }

    private static func uuid() -> Data {
        withUnsafeBytes(of: UUID().uuid) { Data($0) }
    }
}

struct ProtobufWriter {
    private(set) var data = Data()

    mutating func write(_ value: UInt64, field: UInt64) {
        appendVarint(field << 3)
        appendVarint(value)
    }

    mutating func write(float value: Float, field: UInt64) {
        appendVarint(field << 3 | 5)
        withUnsafeBytes(of: value.bitPattern.littleEndian) { data.append(contentsOf: $0) }
    }

    mutating func write(_ bytes: Data, field: UInt64) {
        appendVarint(field << 3 | 2)
        appendVarint(UInt64(bytes.count))
        data.append(bytes)
    }

    private mutating func appendVarint(_ value: UInt64) {
        var rest = value
        while rest > 0x7f {
            data.append(UInt8(rest & 0x7f) | 0x80)
            rest >>= 7
        }
        data.append(UInt8(rest))
    }
}

@objc(OvernotesPasteboardData)
private final class PasteboardData: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    private let data: Data

    init(_ data: Data) { self.data = data }
    required init?(coder: NSCoder) { nil }
    func encode(with coder: NSCoder) { coder.encode(data as NSData, forKey: "attributedStringData") }
}
