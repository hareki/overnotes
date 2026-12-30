import AppKit
import Carbon.HIToolbox
import OvernotesCore
import SwiftUI

/// A button that shows a shortcut and, once clicked, takes the next key
/// combination as the new one.
struct ShortcutRecorder: View {
    /// What the shortcut is for.
    let name: String
    @Binding var shortcut: Shortcut?
    @Binding var isRecording: Bool

    @ViewState private var monitor: Any?
    @ViewState private var isHovered = false

    var body: some View {
        Button {
            isRecording.toggle()
        } label: {
            Text(isRecording ? "Type shortcut…" : shortcut?.title ?? "Set shortcut…")
                .frame(minWidth: 96)
        }
        .tint(isRecording ? .accentColor : nil)
        .onHover { isHovered = $0 }
        .accessibilityLabel("\(name) shortcut")
        .accessibilityValue(isRecording ? "Recording" : shortcut?.title ?? "None")
        .onChange(of: isRecording) { isRecording ? startMonitoring() : stopMonitoring() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            isRecording = false
        }
        .onDisappear(perform: stopMonitoring)
    }

    private func startMonitoring() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
            if event.type == .leftMouseDown {
                if !isHovered { isRecording = false }
                return event
            }
            record(event)
            return nil
        }
    }

    private func stopMonitoring() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    private func record(_ keyPress: NSEvent) {
        if let recorded = Shortcut(keyPress) {
            shortcut = recorded
            isRecording = false
        } else if keyPress.keyCode == UInt16(kVK_Escape) {
            isRecording = false
        } else {
            NSSound.beep()
        }
    }
}

extension Shortcut {
    init?(_ keyPress: NSEvent) {
        let modifiers: [(NSEvent.ModifierFlags, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        self.init(
            keyCode: Int(keyPress.keyCode),
            modifiers: modifiers.reduce(0) { keyPress.modifierFlags.contains($1.0) ? $0 | $1.1 : $0 })
    }

    var title: String {
        title(typing: KeyboardLayout.current.character(for: CGKeyCode(keyCode), modifiers: Int(modifiers)))
    }
}
