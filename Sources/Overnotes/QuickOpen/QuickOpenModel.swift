import Foundation
import Observation
import OvernotesCore

/// What Quick Open lists and which result is selected.
@MainActor @Observable
final class QuickOpenModel {
    var query = "" {
        didSet { if query != oldValue { search() } }
    }
    private(set) var results: [SearchResult] = []
    private(set) var selection: SearchResult.ID?
    /// The query that `results` answers, or nil until the notes are loaded.
    private(set) var listedQuery: String?
    /// Why there are no notes to list. It may pass.
    private(set) var failure: NoteStore.Failure?
    /// How much Notes enlarges notes.
    let noteZoom: Double
    let open: (NoteDestination) -> Void

    /// The note that Notes showed when Quick Open appeared.
    let openNote: String?

    private let store = NoteStore()
    @ObservationIgnored private var library: NoteLibrary?
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private var opensWhenListed = false

    init(openNote: String?, noteZoom: Double, open: @escaping (NoteDestination) -> Void) {
        self.openNote = openNote
        self.noteZoom = noteZoom
        self.open = open
    }

    var selected: SearchResult? { results.first { $0.id == selection } }

    /// Loads the notes and keeps up with what Notes saves until `stop`. The store sets
    /// to work at once, while the caller builds the panel.
    func start() {
        following = Task.immediate { await followNotes() }
    }

    /// Drops what is under way, including a Return that still waits for results.
    func stop() {
        following?.cancel()
        searching?.cancel()
    }

    func moveSelection(by offset: Int) {
        guard let index = results.firstIndex(where: { $0.id == selection }) else { return }
        selection = results[min(max(index + offset, 0), results.count - 1)].id
    }

    /// Return can beat the results for the last letters typed. It then opens the
    /// first of them as soon as they are in.
    func openSelection() {
        if failure != nil { return }
        guard listedQuery == query else { return opensWhenListed = true }
        if let selected { open(selected.destination) }
    }

    func preview(of destination: NoteDestination) async -> NotePreview {
        switch destination {
        case .folder(let folder):
            return .folder(library?.notes(in: folder) ?? [])
        case .note(let note):
            if note.isLocked { return .locked }
            return (try? await store.body(of: note)).map(NotePreview.body) ?? .unreadable
        }
    }

    private func followNotes() async {
        while !Task.isCancelled {
            let changed = await Result { try await store.changedLibrary() }
            if Task.isCancelled { return }
            switch changed {
            case .success(let changed):
                failure = nil
                if let changed {
                    library = changed
                    search()
                }
            case .failure(let error):
                // Notes that are listed already are better than none.
                if library == nil {
                    failure = error as? NoteStore.Failure
                    opensWhenListed = false
                }
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func search() {
        guard let library else { return }
        searching?.cancel()
        searching = Task { [query, openNote] in
            let results = await Self.results(for: query, in: library, openNote: openNote)
            guard !Task.isCancelled else { return }
            self.results = results
            if query != listedQuery || selected == nil { selection = results.first?.id }
            listedQuery = query
            if opensWhenListed {
                opensWhenListed = false
                openSelection()
            }
        }
    }

    @concurrent
    private nonisolated static func results(
        for query: String, in library: NoteLibrary, openNote: String?
    ) async -> [SearchResult] {
        library.results(for: query, openNote: openNote)
    }
}
