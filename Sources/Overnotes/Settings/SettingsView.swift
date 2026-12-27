import OvernotesCore
import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: Preferences
    let hotKey: ScopedHotKey
    let access: NotesAccess
    let notesCommand: (Shortcut) -> String?

    @ViewState private var isRecording = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    ShortcutRecorder(shortcut: $preferences.quickOpenShortcut, isRecording: $isRecording)
                    Button("Reset") { preferences.quickOpenShortcut = Preferences.defaultQuickOpenShortcut }
                        .disabled(preferences.quickOpenShortcut == Preferences.defaultQuickOpenShortcut)
                } label: {
                    Text("Quick Open shortcut")
                    shortcutNote
                }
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
            }
            Section {
                LabeledContent {
                    Button("Open System Settings…", action: NotesAccess.openSystemSettings)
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
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 480)
        .fixedSize()
    }

    private var shortcutNote: Text {
        let title = preferences.quickOpenShortcut.title
        return if isRecording {
            Text("Include ⌘, ⌃ or ⌥. Escape cancels.")
        } else if hotKey.isTaken {
            Text("\(warning) Another app uses \(title), so it does not reach Overnotes.")
        } else if let command = notesCommand(preferences.quickOpenShortcut) {
            Text("\(warning) Replaces “\(command)” in Notes, which also uses \(title).")
        } else {
            Text("Works while Notes is in front.")
        }
    }

    private var accessNote: Text {
        access.isAllowed
            ? Text("\(Text(Image(systemName: "checkmark.circle.fill")).foregroundStyle(.green)) Overnotes can control Notes.")
            : Text("\(warning) Overnotes cannot control Notes yet.")
    }

    private var warning: Text {
        Text(Image(systemName: "exclamationmark.triangle.fill")).foregroundStyle(.orange)
    }
}
