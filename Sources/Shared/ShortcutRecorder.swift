import AppKit
import Carbon
import SwiftUI

/// A settings row that records a global shortcut for one action.
struct ShortcutRecorder: View {
    let action: ShortcutAction
    @ObservedObject private var center = ShortcutCenter.shared

    @State private var recording = false
    @State private var monitor: Any?
    @State private var hint: String?
    /// Bumped when MacPilot becomes active, so conflicts are rechecked after visiting System Settings.
    @State private var refresh = 0

    var body: some View {
        let current = center.shortcut(for: action)
        let conflict = current.flatMap { SystemShortcuts.conflict(with: $0) }
        let _ = refresh

        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(action.title) {
                HStack(spacing: 6) {
                    Button(action: toggleRecording) {
                        Text(recording ? "Type shortcut…" : (current?.display ?? "None"))
                            .monospacedDigit()
                            .frame(minWidth: 110)
                            .foregroundStyle(current == nil && !recording ? .secondary : .primary)
                    }
                    .buttonStyle(.bordered)
                    .tint(recording ? .accentColor : nil)
                    .help(recording ? "Press the new shortcut. Esc cancels, ⌫ clears." : "Click to change")

                    if current != nil && !recording {
                        Button { center.set(nil, for: action) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help("Remove shortcut")
                    }
                    if current != action.defaultShortcut && !recording {
                        Button { center.resetToDefault(action) } label: { Image(systemName: "arrow.counterclockwise") }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help("Reset to default (\(action.defaultShortcut?.display ?? "none"))")
                    }
                }
            }

            if recording {
                Note(icon: "keyboard", color: .secondary,
                     text: hint ?? "Press the keys you want. Esc cancels, ⌫ removes the shortcut.")
            } else if let conflict {
                WarningBox(
                    title: "\(conflict.shortcut.display) won't work yet",
                    text: "macOS uses it for “\(conflict.name)” and gets it first. Turn that off in System Settings → Keyboard → Keyboard Shortcuts\(SystemShortcuts.screenshotIDs.contains(conflict.id) ? " → Screenshots" : "") so MacPilot can use it."
                ) {
                    Button("Open Keyboard Shortcuts…") { SystemShortcuts.openKeyboardShortcutsSettings() }
                }
            } else if center.failed.contains(action) {
                WarningBox(
                    title: "\(current?.display ?? "This shortcut") is taken",
                    text: "Another app is already using it. Pick a different shortcut."
                ) { EmptyView() }
            }
        }
        .onDisappear(perform: stopRecording)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh += 1
        }
    }

    private func toggleRecording() {
        if recording {
            stopRecording()
        } else if Self.confirmSystemShortcuts() {
            startRecording()
        }
    }

    private static let hideWarningKey = "shortcuts.hideSystemShortcutWarning"

    /// Explains which keys macOS reserves before recording starts.
    /// Returns true when the user wants to go ahead and record.
    private static func confirmSystemShortcuts() -> Bool {
        guard !UserDefaults.standard.bool(forKey: hideWarningKey) else { return true }
        let entries = SystemShortcuts.enabledScreenshotShortcuts()

        let alert = NSAlert()
        alert.alertStyle = .informational
        if entries.isEmpty {
            alert.messageText = "Before you record a shortcut"
            alert.informativeText = """
            macOS's own screenshot shortcuts are turned off, so ⇧⌘3, ⇧⌘4 and ⇧⌘5 are free for MacPilot.

            Other keys macOS uses (like ⌘Space for Spotlight) still won't register. If a shortcut you press doesn't show up, turn it off in System Settings → Keyboard → Keyboard Shortcuts first.

            After you click OK, press the keys you want. Esc cancels, ⌫ removes the shortcut.
            """
        } else {
            var seen = Set<String>()
            let keys = entries.map(\.shortcut.display).filter { seen.insert($0).inserted }.joined(separator: "   ")
            alert.messageText = "Some shortcuts are taken by macOS"
            alert.informativeText = """
            macOS's own screenshot shortcuts are turned on:

            \(keys)

            macOS gets these keys before any app, so MacPilot can't record or use them while they're on.

            To use one for MacPilot, first turn it off in System Settings → Keyboard → Keyboard Shortcuts → Screenshots, then come back and record it.
            """
        }
        alert.addButton(withTitle: "OK, Record Shortcut")
        alert.addButton(withTitle: "Open Keyboard Shortcuts…")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't show this again"

        let response = alert.runModal()
        if alert.suppressionButton?.state == .on {
            UserDefaults.standard.set(true, forKey: hideWarningKey)
        }
        switch response {
        case .alertFirstButtonReturn:
            return true
        case .alertSecondButtonReturn:
            SystemShortcuts.openKeyboardShortcutsSettings()
            return false
        default:
            return false
        }
    }

    private func startRecording() {
        hint = nil
        recording = true
        center.isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch Int(event.keyCode) {
            case kVK_Escape where event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty:
                stopRecording()
            case kVK_Delete where event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
                 kVK_ForwardDelete where event.modifierFlags.intersection([.command, .option, .control]).isEmpty:
                center.set(nil, for: action)
                stopRecording()
            default:
                if let shortcut = Shortcut(event: event) {
                    center.set(shortcut, for: action)
                    stopRecording()
                } else {
                    hint = "Include at least one of ⌘, ⌥ or ⌃ (or use an F-key)."
                }
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            center.isRecording = false
        }
    }
}

/// Banner shown when macOS's own screenshot shortcuts are still turned on.
struct SystemScreenshotShortcutsNote: View {
    @State private var entries = SystemShortcuts.enabledScreenshotShortcuts()

    var body: some View {
        Group {
            if !entries.isEmpty {
                WarningBox(
                    title: "macOS screenshot shortcuts are on: \(Self.list(entries))",
                    text: "macOS gets these keys first. To use any of them for MacPilot, turn them off in System Settings → Keyboard → Keyboard Shortcuts → Screenshots."
                ) {
                    Button("Open Keyboard Shortcuts…") { SystemShortcuts.openKeyboardShortcutsSettings() }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            entries = SystemShortcuts.enabledScreenshotShortcuts()
        }
    }

    private static func list(_ entries: [SystemShortcuts.Entry]) -> String {
        var seen = Set<String>()
        return entries.map(\.shortcut.display).filter { seen.insert($0).inserted }.joined(separator: ", ")
    }
}

private struct Note: View {
    let icon: String
    let color: Color
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// An orange, boxed warning that is hard to miss.
private struct WarningBox<Actions: View>: View {
    let title: String
    let text: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.semibold)
                Text(text).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                actions.padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.5)))
    }
}
