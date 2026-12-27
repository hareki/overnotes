import OvernotesCore
import SwiftUI
import UniformTypeIdentifiers

/// The text of a note with the look it has in Notes.
struct NoteBodyView: View {
    let noteBody: NoteBody

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(noteBody.paragraphs.enumerated()), id: \.offset) { ParagraphView(paragraph: $1) }
        }
    }
}

private struct ParagraphView: View {
    let paragraph: NoteBody.Paragraph

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            marker
            VStack(alignment: horizontalAlignment, spacing: 6) {
                if !paragraph.spans.isEmpty || paragraph.attachments.isEmpty {
                    text
                }
                ForEach(Array(paragraph.attachments.enumerated()), id: \.offset) { AttachmentView(type: $1) }
            }
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: horizontalAlignment, vertical: .center))
        }
        .padding(.leading, CGFloat(paragraph.indent) * 20)
        .padding(.vertical, 2.5)
        .padding(.leading, paragraph.isQuote ? 14 : 0)
        .overlay(alignment: .leading) {
            if paragraph.isQuote { Rectangle().fill(.tertiary).frame(width: 3) }
        }
        .padding(.top, spaceAbove)
    }

    @ViewBuilder private var text: some View {
        // An empty paragraph is as tall as one with text.
        let text = Text(paragraph.spans.isEmpty ? " " : paragraph.attributedText)
            .font(font)
            .multilineTextAlignment(textAlignment)
        if paragraph.style == .monostyled {
            text
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
                .padding(.vertical, 4)
        } else {
            text.foregroundStyle(paragraph.isChecked ? .secondary : .primary)
        }
    }

    @ViewBuilder private var marker: some View {
        switch paragraph.style {
        case .bulleted: Text("•").fontWeight(.black).frame(minWidth: 18)
        case .dashed: Text("–").frame(minWidth: 18)
        case .numbered: Text("\(paragraph.number ?? 1).").monospacedDigit().frame(minWidth: 18, alignment: .trailing)
        case .checklist:
            Image(systemName: paragraph.isChecked ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(paragraph.isChecked ? AnyShapeStyle(.yellow) : AnyShapeStyle(.secondary))
                .frame(minWidth: 18)
        case .title, .heading, .subheading, .body, .monostyled: EmptyView()
        }
    }

    private var font: Font {
        switch paragraph.style {
        case .title: .title2.bold()
        case .heading: .title3.bold()
        case .subheading: .headline
        case .monostyled: .body.monospaced()
        case .body, .bulleted, .dashed, .numbered, .checklist: .body
        }
    }

    private var spaceAbove: CGFloat {
        switch paragraph.style {
        case .heading: 10
        case .subheading: 6
        case .title, .body, .monostyled, .bulleted, .dashed, .numbered, .checklist: 0
        }
    }

    private var horizontalAlignment: HorizontalAlignment {
        switch paragraph.alignment {
        case .natural, .justified: .leading
        case .center: .center
        case .right: .trailing
        }
    }

    private var textAlignment: TextAlignment {
        switch paragraph.alignment {
        case .natural, .justified: .leading
        case .center: .center
        case .right: .trailing
        }
    }
}

/// Stands in for what the preview leaves to Notes.
private struct AttachmentView: View {
    let type: String

    var body: some View {
        if type == NoteBody.divider {
            Divider().padding(.vertical, 6)
        } else {
            let (name, symbol) = description
            Label(name, systemImage: symbol)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
        }
    }

    private var description: (name: String, symbol: String) {
        switch type {
        case "com.apple.notes.table": return ("Table", "tablecells")
        case "com.apple.notes.gallery", "com.apple.paper.doc.scan": return ("Scan", "document.viewfinder")
        case "com.apple.paper", "com.apple.drawing", "com.apple.drawing.2": return ("Drawing", "scribble")
        default: break
        }
        let type = UTType(type)
        let known: [(UTType, String, String)] = [
            (.image, "Image", "photo"), (.movie, "Video", "video"), (.audio, "Audio", "waveform"),
            (.pdf, "PDF", "text.document"), (.url, "Link", "link"),
        ]
        guard let (_, name, symbol) = known.first(where: { type?.conforms(to: $0.0) == true })
        else { return ("Attachment", "paperclip") }
        return (name, symbol)
    }
}

extension NoteBody.Paragraph {
    fileprivate var attributedText: AttributedString {
        spans.reduce(into: AttributedString()) { $0 += $1.attributedText }
    }
}

extension NoteBody.Span {
    fileprivate var attributedText: AttributedString {
        var text = AttributedString(run.text)
        var emphasis: InlinePresentationIntent = []
        if run.bold { emphasis.insert(.stronglyEmphasized) }
        if run.italic { emphasis.insert(.emphasized) }
        if !emphasis.isEmpty { text.inlinePresentationIntent = emphasis }
        if run.underline { text.underlineStyle = .single }
        if run.strikethrough { text.strikethroughStyle = .single }
        text.link = run.link
        text.backgroundColor = run.highlight?.color.opacity(0.3)
        text.foregroundColor = tint?.color
        return text
    }
}

extension NoteBody.Span.Tint {
    /// Leaves out grays. They mostly come from text pasted out of a light window
    /// and would be hard to read in a dark one.
    fileprivate var color: Color? {
        switch self {
        case .accent: return .accentColor
        case .rgb(let red, let green, let blue):
            guard max(red, green, blue) - min(red, green, blue) > 0.1 else { return nil }
            return Color(red: red, green: green, blue: blue)
        }
    }
}

extension StyledRun.Highlight {
    fileprivate var color: Color {
        switch self {
        case .purple: .purple
        case .pink: .pink
        case .orange: .orange
        case .mint: .mint
        case .blue: .blue
        }
    }
}
