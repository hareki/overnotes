import OvernotesCore
import SwiftUI

@MainActor @Observable
final class SelectionToolbarModel {
    var styles = SelectionStyles()
}

struct SelectionToolbar: View {
    /// Room for the shadow that glass draws around itself.
    static let margin: CGFloat = 24

    let model: SelectionToolbarModel
    let perform: (NotesCommand) -> Void

    var body: some View {
        HStack(spacing: 0) {
            button(.showWritingTools, "apple.writing.tools")
            Divider().frame(height: 18).padding(.horizontal, 4)
            menu("Paragraph Style", "textformat.alt", groups: Self.paragraphStyles, current: model.styles.paragraph)
            button(.bold, "bold")
            button(.italic, "italic")
            button(.underline, "underline")
            button(.strikethrough, "strikethrough")
            button(.addLink, "link")
            menu("Alignment", alignmentSymbol, groups: [Self.alignments], current: model.styles.alignment)
            button(.checklist, "checklist")
        }
        .padding(.horizontal, 4)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .padding(Self.margin)
        .fixedSize()
    }

    private func button(_ command: NotesCommand, _ symbol: String) -> some View {
        Button { perform(command) } label: { Image(systemName: symbol) }
            .buttonStyle(ToolbarButtonStyle(isOn: isOn(command)))
            .help(command.name)
            .accessibilityLabel(command.name)
    }

    private func menu(
        _ name: String, _ symbol: String, groups: [[NotesCommand]], current: NotesCommand?
    ) -> some View {
        Menu {
            ForEach(groups, id: \.self) { group in
                Section {
                    ForEach(group, id: \.self) { command in
                        Toggle(command.name, isOn: .init(
                            get: { command == current },
                            set: { isOn in perform(isOn ? command : command.opposite) }))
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

    private static let paragraphStyles: [[NotesCommand]] = [
        [.title, .heading, .subheading, .body, .monostyled],
        [.bulletedList, .dashedList, .numberedList],
        [.blockQuote],
    ]

    private static let alignments: [NotesCommand] = [.alignLeft, .alignCenter, .alignRight, .justify]
}

extension NotesCommand {
    /// Runs when the command is chosen in a menu that shows it checked.
    fileprivate var opposite: NotesCommand {
        switch self {
        case .alignLeft, .alignCenter, .alignRight, .justify: .alignLeft
        case .blockQuote: .blockQuote
        default: .body
        }
    }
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
