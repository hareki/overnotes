import OvernotesCore
import SwiftUI

@MainActor @Observable
final class SelectionToolbarModel {
    var styles = SelectionStyles()
    @ObservationIgnored var perform: (NotesCommand) -> Void = { _ in }
}

struct SelectionToolbar: View {
    /// Room for the shadow that glass draws around itself.
    static let margin: CGFloat = 24

    let model: SelectionToolbarModel

    var body: some View {
        HStack(spacing: 0) {
            button(.showWritingTools, "Show Writing Tools", "apple.writing.tools")
            Divider().frame(height: 18).padding(.horizontal, 4)
            menu("Paragraph Style", "textformat.alt", groups: Self.paragraphStyles, current: model.styles.paragraph)
            button(.bold, "Bold", "bold")
            button(.italic, "Italic", "italic")
            button(.underline, "Underline", "underline")
            button(.strikethrough, "Strikethrough", "strikethrough")
            button(.addLink, "Add Link", "link")
            menu("Alignment", alignmentSymbol, groups: [Self.alignments], current: model.styles.alignment)
            button(.checklist, "Checklist", "checklist")
        }
        .padding(.horizontal, 4)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .padding(Self.margin)
        .fixedSize()
    }

    private func button(_ command: NotesCommand, _ name: String, _ symbol: String) -> some View {
        Button { model.perform(command) } label: { Image(systemName: symbol) }
            .buttonStyle(ToolbarButtonStyle(isOn: isOn(command)))
            .help(name)
            .accessibilityLabel(name)
    }

    private func menu(
        _ name: String, _ symbol: String, groups: [[MenuEntry]], current: NotesCommand?
    ) -> some View {
        Menu {
            ForEach(groups, id: \.first?.name) { group in
                Section {
                    ForEach(group, id: \.name) { entry in
                        Toggle(entry.name, isOn: .init(
                            get: { entry.command == current },
                            set: { isOn in model.perform(isOn ? entry.command : entry.opposite) }))
                    }
                }
            }
        } label: {
            Image(systemName: symbol)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(ToolbarButtonStyle(isOn: false))
        .help(name)
        .accessibilityLabel(name)
    }

    private func isOn(_ command: NotesCommand) -> Bool {
        model.styles.inline.contains(command) || model.styles.paragraph == command
    }

    private var alignmentSymbol: String {
        switch model.styles.alignment {
        case .alignCenter: "text.aligncenter"
        case .alignRight: "text.alignright"
        case .justify: "text.justify"
        default: "text.alignleft"
        }
    }

    private struct MenuEntry {
        let command: NotesCommand
        let name: String
        /// Runs when the entry is chosen while it is checked.
        var opposite = NotesCommand.body
    }

    private static let paragraphStyles: [[MenuEntry]] = [
        [
            .init(command: .title, name: "Title"),
            .init(command: .heading, name: "Heading"),
            .init(command: .subheading, name: "Subheading"),
            .init(command: .body, name: "Body"),
            .init(command: .monostyled, name: "Monostyled"),
        ],
        [
            .init(command: .bulletedList, name: "Bulleted List"),
            .init(command: .dashedList, name: "Dashed List"),
            .init(command: .numberedList, name: "Numbered List"),
        ],
        [.init(command: .blockQuote, name: "Block Quote", opposite: .blockQuote)],
    ]

    private static let alignments: [MenuEntry] = [
        .init(command: .alignLeft, name: "Align Left", opposite: .alignLeft),
        .init(command: .alignCenter, name: "Center", opposite: .alignLeft),
        .init(command: .alignRight, name: "Align Right", opposite: .alignLeft),
        .init(command: .justify, name: "Justify", opposite: .alignLeft),
    ]
}

private struct ToolbarButtonStyle: ButtonStyle {
    let isOn: Bool
    @ViewState private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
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
