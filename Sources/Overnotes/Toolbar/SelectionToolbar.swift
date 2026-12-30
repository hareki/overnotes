import OvernotesCore
import SwiftUI

@MainActor @Observable
final class SelectionToolbarModel {
    var styles = SelectionStyles()
}

struct SelectionToolbar: View {
    let model: SelectionToolbarModel
    let perform: (NotesCommand) -> Void

    var body: some View {
        HStack(spacing: 0) {
            button(.showWritingTools, "apple.writing.tools")
            Divider().frame(height: 18).padding(.horizontal, 4)
            paragraphStyleMenu
            button(.bold, "bold")
            button(.italic, "italic")
            button(.underline, "underline")
            button(.strikethrough, "strikethrough")
            button(.addLink, "link")
            button(.highlight, "highlighter")
            button(.checklist, "checklist")
        }
        .padding(.horizontal, 4)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .fixedSize()
    }

    private func button(_ command: NotesCommand, _ symbol: String) -> some View {
        Button(command.name, systemImage: symbol) { perform(command) }
            .buttonStyle(ToolbarButtonStyle(isOn: isOn(command)))
            .help(command.name)
    }

    private var paragraphStyleMenu: some View {
        Menu("Paragraph Style", systemImage: "textformat.alt") {
            ForEach(Self.paragraphStyles, id: \.self) { group in
                Section {
                    ForEach(group, id: \.self) { command in
                        Toggle(command.name, isOn: .init(
                            get: { isOn(command) },
                            // Block Quote is a switch. Any other style goes back to Body.
                            set: { perform($0 || command == .blockQuote ? command : .body) }))
                    }
                }
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(ToolbarButtonStyle(isOn: false))
        .help("Paragraph Style")
    }

    private func isOn(_ command: NotesCommand) -> Bool {
        model.styles.inline.contains(command) || model.styles.paragraph.contains(command)
    }

    private static let paragraphStyles: [[NotesCommand]] = [
        [.title, .heading, .subheading, .body, .monostyled],
        [.bulletedList, .dashedList, .numberedList],
        [.blockQuote],
    ]
}

private struct ToolbarButtonStyle: ButtonStyle {
    let isOn: Bool
    @ViewState private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .frame(width: 34, height: 28)
            .background(.primary.opacity(fill(isPressed: configuration.isPressed)), in: .capsule)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }

    private func fill(isPressed: Bool) -> Double {
        isPressed ? 0.18 : isHovered ? 0.1 : 0
    }
}
