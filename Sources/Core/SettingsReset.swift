import AppKit
import ServiceManagement

/// Puts features (or the whole app) back to their default settings, after asking.
enum SettingsReset {
    // MARK: Confirmation

    @MainActor
    static func confirmAndReset(_ feature: Feature) {
        guard confirm(
            title: "Reset \(feature.title) to defaults?",
            message: "This resets \(feature.resetDescription).",
            button: "Reset \(feature.title)"
        ) else { return }
        reset(feature)
    }

    @MainActor
    static func confirmAndResetAll() {
        let list = Feature.allCases.map { "• \($0.title): \($0.resetDescription)" }.joined(separator: "\n")
        guard confirm(
            title: "Reset all MacNic settings?",
            message: """
            Everything goes back to how it was on first launch:

            \(list)
            • Features: turned on or off as they were by default
            • Launch at login: turned off
            • Daily update check: turned on

            Your clipboard history is kept.
            """,
            button: "Reset All Settings"
        ) else { return }
        resetAll()
    }

    /// Cancel is the default button, so Return never resets by accident.
    @MainActor
    private static func confirm(title: String, message: String, button: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        let reset = alert.addButton(withTitle: button)
        reset.hasDestructiveAction = true
        reset.keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Resetting

    static func reset(_ feature: Feature) {
        let defaults = UserDefaults.standard
        let shortcuts = ShortcutCenter.shared
        switch feature {
        case .systemMonitor:
            MenuBarConfigStore.shared.reset()
        case .screenshots:
            [ScreenshotPrefs.openEditor, ScreenshotPrefs.saveToDisk, ScreenshotPrefs.saveFolder, ScreenshotPrefs.playSound,
             ScreenshotPrefs.colorFormat]
                .forEach(defaults.removeObject(forKey:))
            [ShortcutAction.captureArea, .captureWindow, .captureFullScreen, .captureText, .pickColor].forEach(shortcuts.resetToDefault)
        case .clipboard:
            [ClipboardPrefs.maxItems, ClipboardPrefs.autoPaste, ClipboardPrefs.showToast, ClipboardPrefs.showInMenuBar]
                .forEach(defaults.removeObject(forKey:))
            shortcuts.resetToDefault(.clipboardPanel)
        case .mouse:
            // The mouse service notices the change and restores macOS's own pointer settings.
            [MousePrefs.reverseVertical, MousePrefs.reverseHorizontal, MousePrefs.reverseTrackpad,
             MousePrefs.linearScroll, MousePrefs.scrollLines, MousePrefs.disableAcceleration, MousePrefs.pointerSpeed,
             MousePrefs.customTrackpadSpeed, MousePrefs.trackpadSpeed, MousePrefs.trackpadScrollSpeed]
                .forEach(defaults.removeObject(forKey:))
        case .displays:
            AppModel.shared.displays.resetToDefaults()
            shortcuts.resetToDefault(.toggleDarkMode)
        case .hiddenIcons:
            AppModel.shared.hiddenIcons.resetToDefaults()
            shortcuts.resetToDefault(.toggleHiddenIcons)
        case .nowPlaying:
            AppModel.shared.nowPlaying.resetToDefaults()
        case .workspaces:
            AppModel.shared.workspaces.resetToDefaults()
        case .quickTools:
            AppModel.shared.quickTools.resetToDefaults()
        }
    }

    static func resetAll() {
        Feature.allCases.forEach(reset)
        AppModel.shared.features.resetToDefaults()
        UserDefaults.standard.removeObject(forKey: "shortcuts.hideSystemShortcutWarning")
        UserDefaults.standard.removeObject(forKey: UpdateChecker.autoCheckKey)
        try? SMAppService.mainApp.unregister()
    }
}

extension Feature {
    /// What "reset to defaults" changes, in plain words.
    var resetDescription: String {
        switch self {
        case .systemMonitor: return "the menu bar layout, styles, labels and update interval"
        case .screenshots: return "shortcuts (back to ⇧⌘2 and ⇧⌘1), and the editor, save, sound and color options"
        case .clipboard: return "the shortcut, history size, auto-paste, copy message and menu bar icon. Your clipboard history is kept"
        case .mouse: return "scrolling and pointer settings, back to normal macOS behavior"
        case .displays: return "each display to its default resolution, removes software dimming, and clears the dark mode shortcut"
        case .hiddenIcons: return "the shortcut, timing and divider position, and shows all icons"
        case .nowPlaying: return "which screens show the player, and the animation"
        case .workspaces: return "the workspace shortcuts. Your workspaces are kept"
        case .quickTools: return "the shortcuts and keep awake options, and turns every switch off"
        }
    }
}
