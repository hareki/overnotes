import OvernotesCore
import SwiftUI

enum NotePreview {
    case body(NoteBody)
    case locked
    case unreadable
    case folder([NoteSummary])
}

/// Shows the selected note as Notes would, only smaller, or lists the notes of the selected folder.
struct PreviewPane: View {
    let model: QuickOpenModel
    /// Stays on the previous selection until the preview of the next one is ready.
    @ViewState private var shown: (destination: NoteDestination, preview: NotePreview)?

    /// Follows the zoom of Notes, but stays below it because the preview is much narrower.
    private var zoom: Double { model.noteZoom * 0.9 }

    var body: some View {
        let destination = model.selected?.destination
        ScrollView {
            if let shown {
                VStack(alignment: .leading, spacing: 12) {
                    Text(shown.destination.location.joined(separator: " › "))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    content(shown.preview, of: shown.destination)
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .id(shown?.destination.id)
        .task(id: destination) {
            guard let destination else { return }
            let preview = await model.preview(of: destination)
            if !Task.isCancelled { shown = (destination, preview) }
        }
    }

    @ViewBuilder private func content(_ preview: NotePreview, of destination: NoteDestination) -> some View {
        switch preview {
        case .body(let body):
            NoteBodyView(noteBody: body, zoom: zoom)
        case .locked:
            title(destination)
            Label("This note is locked. Open it to read it in Notes.", systemImage: "lock")
                .foregroundStyle(.secondary)
        case .unreadable:
            title(destination)
            Text("No preview for this note.")
                .foregroundStyle(.secondary)
        case .folder(let notes):
            title(destination)
            LazyVStack(spacing: 0) {
                ForEach(notes) { ResultRow(model: model, result: SearchResult(.note($0))) }
            }
            .padding(.horizontal, -10)
        }
    }

    private func title(_ destination: NoteDestination) -> some View {
        Text(destination.title).font(.noteTitle(zoom: zoom))
    }
}

extension NoteDestination {
    fileprivate var location: [String] {
        switch self {
        case .note(let note): note.folder.path
        case .folder(let folder): folder.location
        }
    }
}
