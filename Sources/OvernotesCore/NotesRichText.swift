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

/// Encodes styled text the way Notes puts its own text on the pasteboard, so that
/// one paste carries exact native formatting.
///
/// The payload is a keyed archive of Notes' private `ICNotePasteboardData`, which
/// wraps the protobuf that Notes also uses for note bodies.
public enum NotesRichText {
    public static let pasteboardType = "com.apple.notes.richtext"

    /// The paragraph that text comes as.
    public enum Paragraph: Sendable {
        case title, heading, subheading
        /// A checklist item that is checked off.
        case checkedItem
    }

    /// - Parameter paragraph: nil for text that joins the paragraph it is pasted into. At the
    ///   start of a heading, that would turn it into body text.
    public static func archive(_ runs: [StyledRun], as paragraph: Paragraph?) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.setClassName("ICNotePasteboardData", for: PasteboardData.self)
        archiver.encode(PasteboardData(encode(runs, as: paragraph)), forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    static func encode(_ runs: [StyledRun], as paragraph: Paragraph? = nil) -> Data {
        var string = ProtobufWriter()
        string.write(Data(runs.map(\.text).joined().utf8), field: 2)
        for run in runs {
            string.write(encode(run, as: paragraph), field: 5)
        }
        return string.data
    }

    private static func encode(_ run: StyledRun, as paragraph: Paragraph?) -> Data {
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

    private static func encode(_ paragraph: Paragraph) -> Data {
        let style: NoteBody.Paragraph.Style = switch paragraph {
        case .title: .title
        case .heading: .heading
        case .subheading: .subheading
        case .checkedItem: .checklist
        }
        var writer = ProtobufWriter()
        writer.write(style.rawValue, field: 1)
        guard paragraph == .checkedItem else { return writer.data }

        var todo = ProtobufWriter()
        todo.write(uuid(), field: 1)
        todo.write(1, field: 2)
        writer.write(1, field: 3)
        writer.write(todo.data, field: 5)
        writer.write(uuid(), field: 9)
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
