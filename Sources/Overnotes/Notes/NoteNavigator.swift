import AppKit
import ApplicationServices
import OvernotesAccessibility
import OvernotesCore

/// Goes to the note above or below the open one, in the order that Notes lists them.
@MainActor
final class NoteNavigator {
    private let application: AXUIElement
    private let menu: NotesMenu
    /// Steps still to take, each of which starts where the one before it went.
    private var steps: [ListStep] = []
    private var walk: Task<Void, Never>?
    /// Runs until the note of the last step shows.
    private var arrival: Task<Void, Never>?
    /// The note of the last step until its editor shows. It stays for a note that shows
    /// none, as a locked one may, so that the next step can go on from there.
    private var destination: String?

    init(application: AXUIElement, menu: NotesMenu) {
        self.application = application
        self.menu = menu
    }

    func go(_ step: ListStep) {
        steps.append(step)
        guard walk == nil else { return }
        walk = Task {
            while !Task.isCancelled, !steps.isEmpty { await take(steps.removeFirst()) }
            if !Task.isCancelled { walk = nil }
        }
    }

    /// Call when Notes stops being the active app. A step taken after that would bring it back.
    func stop() {
        steps = []
        walk?.cancel()
        walk = nil
        arrival?.cancel()
        arrival = nil
    }

    private func take(_ step: ListStep) async {
        // Without a window, Notes may just be too busy to answer, which says nothing about a list.
        guard let window = application.focusedWindow else { return NSSound.beep() }
        if let list = NoteList(shownIn: window) {
            // Someone who goes through the list stays there.
            let staysInList = list.hasFocus
            guard let note = list.select(step) else { return NSSound.beep() }
            if !staysInList { arrive(at: note) }
        } else {
            let note = await neighbor(step)
            if Task.isCancelled { return }
            guard let note else { return NSSound.beep() }
            _ = try? await NSWorkspace.shared.open(NoteDestination.url(ofNote: note), configuration: .init())
            if !Task.isCancelled { arrive(at: note) }
        }
    }

    /// Without a list, the order of the folder that the open note is in counts.
    private func neighbor(_ step: ListStep) async -> String? {
        // Until a step arrives, Notes still shows the note before it.
        let shown = arrival == nil ? NoteEditor(shownIn: application)?.noteIdentifier : nil
        guard let open = shown ?? destination,
              let contents = try? await NoteStore().folderContents(around: open),
              let notes = contents.listed(defaultOrder: menu.defaultNoteOrder)
        else { return nil }
        return step.positions(from: notes.firstIndex(of: open), count: notes.count).first.map { notes[$0] }
    }

    private func arrive(at note: String) {
        destination = note
        arrival?.cancel()
        arrival = Task {
            let isShown = await NoteEditor.focus(note, in: application)
            if Task.isCancelled { return }
            arrival = nil
            if isShown { destination = nil }
        }
    }
}
