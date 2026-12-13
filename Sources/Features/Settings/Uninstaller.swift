import AppKit
import ServiceManagement

/// Removes MacPilot from this Mac: login item, permissions, data, and the app itself (to the Trash).
enum Uninstaller {
    private static var bundleID: String { Bundle.main.bundleIdentifier ?? "com.macpilot.app" }

    /// Asks for confirmation, then uninstalls and quits. Does nothing if the user cancels.
    @MainActor
    static func run() {
        NSApp.activate(ignoringOtherApps: true)
        guard let keepData = confirm() else { return }

        // Put the Mac back the way it was before quitting.
        AppModel.shared.features.enabled.forEach { AppModel.shared.features.setEnabled($0, false) }
        try? SMAppService.mainApp.unregister()
        resetPermissions()

        let appURL = Bundle.main.bundleURL
        var trashError: Error?
        do {
            try FileManager.default.trashItem(at: appURL, resultingItemURL: nil)
        } catch {
            trashError = error
        }

        if !keepData {
            // MacPilot may still write settings while quitting, so data is removed after it has exited.
            removeDataAfterExit()
        }

        let done = NSAlert()
        if let trashError {
            done.alertStyle = .warning
            done.messageText = "MacPilot was almost uninstalled"
            done.informativeText = """
            Everything else was removed, but the app couldn't be moved to the Trash:
            \(trashError.localizedDescription)

            Drag MacPilot from \(appURL.deletingLastPathComponent().path) to the Trash yourself.
            """
        } else {
            done.messageText = "MacPilot has been uninstalled"
            done.informativeText = keepData
                ? "The app is in the Trash. Your settings and clipboard history were kept, in case you reinstall."
                : "The app is in the Trash, and its settings and clipboard history have been removed."
        }
        done.addButton(withTitle: "Quit")
        done.runModal()
        NSApp.terminate(nil)
    }

    /// Returns nil if cancelled, otherwise whether to keep settings and data.
    @MainActor
    private static func confirm() -> Bool? {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Uninstall MacPilot?"
        alert.informativeText = """
        This will:
        • Turn off all MacPilot features and restore your mouse and display settings
        • Stop MacPilot from opening at login
        • Remove its Screen Recording and Accessibility permissions
        • Delete its settings and clipboard history (unless you keep them below)
        • Move MacPilot to the Trash and quit

        You can't undo this from inside MacPilot.
        """
        let uninstall = alert.addButton(withTitle: "Uninstall")
        uninstall.hasDestructiveAction = true
        uninstall.keyEquivalent = ""
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\r"

        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Keep my settings and clipboard history"
        alert.suppressionButton?.state = .off

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return alert.suppressionButton?.state == .on
    }

    private static func resetPermissions() {
        for service in ["Accessibility", "ScreenCapture"] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", service, bundleID]
            try? process.run()
            process.waitUntilExit()
        }
    }

    /// Starts a small background script that waits for MacPilot to exit, then deletes its data.
    private static func removeDataAfterExit() {
        let home = NSHomeDirectory()
        let paths = [
            "\(home)/Library/Application Support/MacPilot",
            "\(home)/Library/Caches/\(bundleID)",
            "\(home)/Library/Saved Application State/\(bundleID).savedState",
            "\(home)/Library/HTTPStorages/\(bundleID)",
        ]
        let quoted = paths.map { "'\($0.replacingOccurrences(of: "'", with: "'\\''"))'" }.joined(separator: " ")
        let script = """
        while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done
        defaults delete \(bundleID) 2>/dev/null
        rm -f '\(home)/Library/Preferences/\(bundleID).plist'
        rm -rf \(quoted)
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        try? process.run()
    }
}
