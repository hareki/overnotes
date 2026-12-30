import OvernotesCore
import SwiftUI

struct QuickOpenView: View {
    @Bindable var model: QuickOpenModel
    let close: () -> Void
    let openSettings: () -> Void

    @AppStorage("quickOpenShowsPreview") private var showsPreview = true
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.colorScheme) private var colorScheme

    private static let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
    private static let width: CGFloat = 800
    private static let widthWithoutPreview: CGFloat = 520
    private static let previewWidth: CGFloat = 376

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(.system(size: 14))
        .frame(width: showsPreview ? Self.width : Self.widthWithoutPreview, height: 460)
        .clipShape(Self.shape)
        // Behind the content, because macOS brightens the colors of what is in the glass.
        .background { Color.clear.glassEffect(glass, in: Self.shape) }
        .animation(reducesMotion ? nil : .smooth(duration: 0.25), value: showsPreview)
        // The window keeps one size, so only the glass has to move.
        .frame(width: Self.width)
    }

    /// Dark glass is lighter than the note behind it, which makes the text hard to read.
    private var glass: Glass { .regular.tint(colorScheme == .dark ? .black.opacity(0.4) : nil) }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.secondary)
            SearchField(prompt: "Search notes or folders", text: $model.query, perform: perform)
            HStack(spacing: 2) {
                Button("Settings", systemImage: "gearshape", action: openSettings)
                    .foregroundStyle(.secondary)
                    .keyboardShortcut(",")
                    .help("Overnotes Settings (⌘,)")
                Button("Preview", systemImage: "sidebar.right") { showsPreview.toggle() }
                    .foregroundStyle(showsPreview ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .keyboardShortcut("y")
                    .help(showsPreview ? "Hide Preview (⌘Y)" : "Show Preview (⌘Y)")
            }
            .buttonStyle(HeaderButtonStyle())
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(height: 52)
    }

    @ViewBuilder private var content: some View {
        if let failure = model.failure {
            FailureNotice(failure: failure)
        } else if let query = model.listedQuery {
            if model.results.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("No Notes", systemImage: "note.text")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            } else {
                HStack(spacing: 0) {
                    ResultList(model: model)
                    if showsPreview {
                        Divider()
                        PreviewPane(model: model)
                            .frame(width: Self.previewWidth)
                    }
                }
            }
        } else {
            Color.clear
        }
    }

    private func perform(_ command: SearchField.Command) {
        switch command {
        case .up: model.moveSelection(by: -1)
        case .down: model.moveSelection(by: 1)
        case .open: model.openSelection()
        case .close: close()
        }
    }
}

private struct HeaderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 17))
            .frame(width: 32, height: 32)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct ResultList: View {
    let model: QuickOpenModel

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(model.results) {
                        ResultRow(model: model, result: $0, isSelected: $0.id == model.selection)
                    }
                }
            }
            .contentMargins(8, for: .scrollContent)
            .onChange(of: model.selection) { showSelection(in: scroll) }
            // The best match can stay the same while it is scrolled out of view.
            .onChange(of: model.listedQuery) { showSelection(in: scroll) }
        }
    }

    private func showSelection(in scroll: ScrollViewProxy) {
        if let selection = model.selection { scroll.scrollTo(selection) }
    }
}

struct ResultRow: View {
    let model: QuickOpenModel
    let result: SearchResult
    var isSelected = false

    var body: some View {
        Button { model.open(result.destination) } label: { label }
            .buttonStyle(.plain)
    }

    private var label: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(title)
                // Pure white in dark mode, where the label color is a bit dimmer.
                .foregroundStyle(Color(nsColor: .textColor))
                .lineLimit(1)
                .layoutPriority(1)
            if let excerpt = result.excerpt {
                Text("…\(excerpt)")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if case .note(let note) = result.destination {
                Text(note.lastUsed.relativeDay())
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var symbol: String {
        switch result.destination {
        case .folder: "folder"
        case .note(let note): note.isLocked ? "lock.document" : "text.document"
        }
    }

    private var title: AttributedString {
        let text = result.destination.title
        var title = AttributedString(text)
        for index in result.matched {
            guard let start = AttributedString.Index(index, within: title) else { continue }
            title[start..<title.index(afterCharacter: start)].inlinePresentationIntent = .stronglyEmphasized
        }
        return title
    }
}

private struct FailureNotice: View {
    let failure: NoteStore.Failure

    var body: some View {
        switch failure {
        case .accessDenied:
            ContentUnavailableView {
                Label("Allow Access to Your Notes", systemImage: "lock.shield")
            } description: {
                Text("""
                    In System Settings, go to Privacy & Security > Full Disk Access and add Overnotes. \
                    If macOS lets you choose folders, the Notes folder is all it needs.
                    """)
            } actions: {
                Button("Open System Settings", action: PrivacySettings.fullDiskAccess.open)
                    .buttonStyle(.borderedProminent)
            }
        case .unreadable(let reason):
            ContentUnavailableView(
                "Can’t Read Your Notes", systemImage: "exclamationmark.triangle",
                description: Text("The Notes database answered: \(reason)."))
        }
    }
}
