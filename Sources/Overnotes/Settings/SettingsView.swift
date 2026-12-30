import OvernotesCore
import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: Preferences
    let hotKeys: ScopedHotKeys
    let access: NotesAccess
    /// Nil while it is not known.
    let isNotesInEnglish: () -> Bool?
    /// The titles of the Notes commands that have one of these shortcuts.
    let notesCommands: (Set<Shortcut>) -> [Shortcut: String]

    @ViewState private var recording: ShortcutAction?
    @ViewState private var replacedCommands: [Shortcut: String] = [:]
    @ViewState private var needsEnglish = false

    var body: some View {
        Form {
            Section {
                ForEach(ShortcutAction.allCases, id: \.self) { action in
                    ShortcutRow(
                        action: action, shortcut: $preferences.shortcuts[action],
                        rival: preferences.shortcuts.rival(of: action), isTaken: hotKeys.taken.contains(action),
                        replacedCommand: preferences.shortcuts[action].flatMap { replacedCommands[$0] },
                        isRecording: Binding {
                            recording == action
                        } set: { isRecording in
                            if isRecording { recording = action } else if recording == action { recording = nil }
                        })
                }
            } footer: {
                Text("Shortcuts work while Notes is in front.")
            }
            Section {
                Toggle(isOn: $preferences.formatsMarkdown) {
                    Text("Format Markdown as you type")
                    Text(verbatim: "Turns # Title, **bold** and [ ] into Notes formatting.")
                }
                Toggle(isOn: $preferences.showsSelectionToolbar) {
                    Text("Show a toolbar for selected text")
                    Text("Formatting buttons appear next to the selection.")
                }
                Toggle(isOn: $preferences.showsAnimations) {
                    Text("Show animations")
                    Text("The toolbar and Quick Open fade in and out.")
                }
            }
            Section {
                LabeledContent {
                    Button("Open System Settings…", action: PrivacySettings.accessibility.open)
                } label: {
                    Text("Access to Notes")
                    accessNote
                }
            } footer: {
                if !access.isAllowed {
                    Text("""
                        Under “System & App Protection Override”, click +, pick Overnotes, then Choose Apps, Notes \
                        and Always.
                        """)
                } else if needsEnglish {
                    Text("""
                        In System Settings, go to General > Language & Region > Applications and set Notes to English. \
                        Then open Notes again.
                        """)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 480)
        .fixedSize()
        .onChange(of: preferences.shortcuts, initial: true, askNotes)
        .onChange(of: access.isAllowed, askNotes)
        // Notes may have been opened since, or its shortcuts changed in System Settings.
        // Quick Open does not activate Overnotes, so it does not have to wait for this.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            askNotes()
        }
    }

    /// Reads Notes' menu bar, which is too slow to repeat whenever the view updates.
    private func askNotes() {
        needsEnglish = isNotesInEnglish() == false
        replacedCommands = notesCommands(Set(preferences.shortcuts.values))
    }

    private var accessNote: Text {
        if !access.isAllowed {
            Text("\(warning) Overnotes cannot control Notes yet.")
        } else if needsEnglish {
            Text("\(warning) Overnotes can control Notes only in English.")
        } else {
            Text("\(Text(Image(systemName: "checkmark.circle.fill")).foregroundStyle(.green)) Overnotes can control Notes.")
        }
    }
}

private struct ShortcutRow: View {
    let action: ShortcutAction
    @Binding var shortcut: Shortcut?
    /// Another action with the same shortcut.
    let rival: ShortcutAction?
    let isTaken: Bool
    /// The command that Notes has for the shortcut.
    let replacedCommand: String?
    @Binding var isRecording: Bool

    var body: some View {
        LabeledContent {
            ShortcutRecorder(name: action.name, shortcut: $shortcut, isRecording: $isRecording)
            Button("Clear") { shortcut = nil }
                .disabled(shortcut == nil)
                .accessibilityLabel("Clear \(action.name) shortcut")
        } label: {
            Text(action.name)
            note
        }
    }

    private var note: Text {
        if isRecording {
            Text("Include ⌘, ⌃ or ⌥. Escape cancels.")
        } else if let rival {
            Text("\(warning) “\(rival.name)” has the same shortcut.")
        } else if isTaken, let shortcut {
            Text("\(warning) Another app uses \(shortcut.title), so it does not reach Overnotes.")
        } else if let replacedCommand, let shortcut {
            Text("\(warning) Replaces “\(replacedCommand)” in Notes, which also uses \(shortcut.title).")
        } else {
            Text(action.purpose)
        }
    }
}

@MainActor private var warning: Text {
    Text(Image(systemName: "exclamationmark.triangle.fill")).foregroundStyle(.orange)
}
