import AppKit
import Carbon
import Combine

// MARK: - Shortcut

struct Shortcut: Codable, Hashable {
    var keyCode: Int
    /// Carbon modifier flags (cmdKey, shiftKey, ...).
    var modifiers: Int
    /// Display name of the key, e.g. "2" or "F5".
    var key: String

    var display: String {
        var s = ""
        if modifiers & controlKey != 0 { s += "⌃" }
        if modifiers & optionKey != 0 { s += "⌥" }
        if modifiers & shiftKey != 0 { s += "⇧" }
        if modifiers & cmdKey != 0 { s += "⌘" }
        return s + key
    }

    /// Cocoa-style modifier bits, as used in macOS's own shortcut preferences.
    var cocoaModifiers: Int {
        var m = 0
        if modifiers & shiftKey != 0 { m |= 0x20000 }
        if modifiers & controlKey != 0 { m |= 0x40000 }
        if modifiers & optionKey != 0 { m |= 0x80000 }
        if modifiers & cmdKey != 0 { m |= 0x100000 }
        return m
    }

    init(keyCode: Int, modifiers: Int, key: String? = nil) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key ?? Self.keyName(for: keyCode)
    }

    init(keyCode: Int, cocoaModifiers: Int) {
        var m = 0
        if cocoaModifiers & 0x20000 != 0 { m |= shiftKey }
        if cocoaModifiers & 0x40000 != 0 { m |= controlKey }
        if cocoaModifiers & 0x80000 != 0 { m |= optionKey }
        if cocoaModifiers & 0x100000 != 0 { m |= cmdKey }
        self.init(keyCode: keyCode, modifiers: m)
    }

    /// Builds a shortcut from a key press. Requires ⌘, ⌥ or ⌃ unless it is a function key.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.shift) { m |= shiftKey }
        let code = Int(event.keyCode)
        guard m & (cmdKey | optionKey | controlKey) != 0 || Self.functionKeys.contains(code) else { return nil }
        self.init(keyCode: code, modifiers: m)
    }

    private static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    /// The key's label on the current keyboard layout.
    static func keyName(for keyCode: Int) -> String {
        if let special = specialKeys[keyCode] { return special }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return "?" }
            var deadKeys: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0,
                                        UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                                        &deadKeys, chars.count, &length, &chars)
            guard status == noErr, length > 0 else { return "?" }
            return String(utf16CodeUnits: chars, count: length).uppercased()
        }
    }
}

// MARK: - Actions

enum ShortcutAction: Hashable, Identifiable {
    case captureArea, captureWindow, captureFullScreen, clipboardPanel, toggleHiddenIcons, toggleDarkMode
    case captureText, pickColor, toggleAwake, toggleMicrophone, toggleDesktopIcons
    /// Opens one of the user's workspaces.
    case workspace(UUID)

    /// The fixed actions. Workspaces come and go, and are loaded separately.
    static let builtIn: [ShortcutAction] = [.captureArea, .captureWindow, .captureFullScreen, .clipboardPanel, .toggleHiddenIcons, .toggleDarkMode,
                                           .captureText, .pickColor, .toggleAwake, .toggleMicrophone, .toggleDesktopIcons]

    /// Used in the saved settings, so these must not change.
    var id: String {
        switch self {
        case .captureArea: return "captureArea"
        case .captureWindow: return "captureWindow"
        case .captureFullScreen: return "captureFullScreen"
        case .clipboardPanel: return "clipboardPanel"
        case .toggleHiddenIcons: return "toggleHiddenIcons"
        case .toggleDarkMode: return "toggleDarkMode"
        case .captureText: return "captureText"
        case .pickColor: return "pickColor"
        case .toggleAwake: return "toggleAwake"
        case .toggleMicrophone: return "toggleMicrophone"
        case .toggleDesktopIcons: return "toggleDesktopIcons"
        case .workspace(let id): return "workspace.\(id.uuidString)"
        }
    }

    var title: String {
        switch self {
        case .captureArea: return "Capture area"
        case .captureWindow: return "Capture window"
        case .captureFullScreen: return "Capture full screen"
        case .clipboardPanel: return "Open clipboard history"
        case .toggleHiddenIcons: return "Show or hide icons"
        case .toggleDarkMode: return "Switch dark mode"
        case .captureText: return "Copy text from screen"
        case .pickColor: return "Pick a color"
        case .toggleAwake: return "Switch keep awake"
        case .toggleMicrophone: return "Mute or unmute"
        case .toggleDesktopIcons: return "Hide or show icons"
        case .workspace: return "Shortcut"
        }
    }

    var defaultShortcut: Shortcut? {
        switch self {
        case .captureArea: return Shortcut(keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey)
        case .captureWindow, .toggleHiddenIcons, .toggleDarkMode, .captureText, .pickColor,
             .toggleAwake, .toggleMicrophone, .toggleDesktopIcons, .workspace: return nil
        case .captureFullScreen: return Shortcut(keyCode: kVK_ANSI_1, modifiers: cmdKey | shiftKey)
        case .clipboardPanel: return Shortcut(keyCode: kVK_ANSI_V, modifiers: cmdKey | optionKey)
        }
    }

    var defaultsKey: String { "shortcut.\(id)" }
}

// MARK: - Center

/// Stores user-assigned shortcuts and registers them as global hot keys
/// for whichever features are currently running.
final class ShortcutCenter: ObservableObject {
    static let shared = ShortcutCenter()

    @Published private(set) var shortcuts: [ShortcutAction: Shortcut] = [:]
    /// Actions whose shortcut could not be registered (taken by another app).
    @Published private(set) var failed: Set<ShortcutAction> = []
    /// While recording, all hot keys are released so the key press reaches the recorder.
    @Published var isRecording = false {
        didSet { if isRecording != oldValue { reregister() } }
    }

    private var handlers: [ShortcutAction: () -> Void] = [:]
    private var hotKeys: [ShortcutAction: HotKey] = [:]
    private let defaults = UserDefaults.standard

    private init() {
        ShortcutAction.builtIn.forEach(load)
    }

    /// Reads an action's saved shortcut.
    func load(_ action: ShortcutAction) {
        if let data = defaults.data(forKey: action.defaultsKey) {
            // Empty data means the user cleared the shortcut.
            if !data.isEmpty, let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data) {
                shortcuts[action] = shortcut
            }
        } else if let shortcut = action.defaultShortcut {
            shortcuts[action] = shortcut
        }
    }

    /// Forgets an action that no longer exists.
    func remove(_ action: ShortcutAction) {
        shortcuts[action] = nil
        handlers[action] = nil
        defaults.removeObject(forKey: action.defaultsKey)
        reregister()
    }

    func shortcut(for action: ShortcutAction) -> Shortcut? {
        shortcuts[action]
    }

    func set(_ shortcut: Shortcut?, for action: ShortcutAction) {
        if let shortcut {
            // One shortcut can trigger only one action.
            for (other, existing) in shortcuts where other != action && existing == shortcut {
                shortcuts[other] = nil
                save(nil, for: other)
            }
        }
        shortcuts[action] = shortcut
        save(shortcut, for: action)
        reregister()
    }

    func resetToDefault(_ action: ShortcutAction) {
        set(action.defaultShortcut, for: action)
    }

    func setHandler(_ action: ShortcutAction, _ handler: (() -> Void)?) {
        handlers[action] = handler
        reregister()
    }

    private func save(_ shortcut: Shortcut?, for action: ShortcutAction) {
        let data = shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        defaults.set(data, forKey: action.defaultsKey)
    }

    private func reregister() {
        hotKeys.removeAll()
        guard !isRecording else {
            failed = []
            return
        }
        var failures = Set<ShortcutAction>()
        for (action, handler) in handlers {
            guard let shortcut = shortcuts[action] else { continue }
            if let hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers, handler: handler) {
                hotKeys[action] = hotKey
            } else {
                failures.insert(action)
            }
        }
        failed = failures
    }
}

// MARK: - macOS's own shortcuts

/// Reads the shortcuts macOS reserves for itself (System Settings → Keyboard → Keyboard Shortcuts).
enum SystemShortcuts {
    struct Entry: Identifiable {
        let id: Int
        let name: String
        let shortcut: Shortcut
    }

    private static let domain = "com.apple.symbolichotkeys" as CFString

    private static let names: [Int: String] = [
        28: "Save picture of screen as a file",
        29: "Copy picture of screen to the clipboard",
        30: "Save picture of selected area as a file",
        31: "Copy picture of selected area to the clipboard",
        184: "Screenshot and recording options",
        32: "Mission Control",
        33: "Application windows",
        36: "Show Desktop",
        64: "Show Spotlight search",
        65: "Show Finder search window",
        60: "Select the previous input source",
        61: "Select next source in Input menu",
        79: "Move left a space",
        81: "Move right a space",
        163: "Show Notification Center",
        175: "Turn Do Not Disturb on/off",
    ]

    static let screenshotIDs: [Int] = [28, 29, 30, 31, 184]

    /// macOS defaults for the screenshot shortcuts, used when the user never changed them.
    private static let screenshotDefaults: [Int: Shortcut] = [
        28: Shortcut(keyCode: kVK_ANSI_3, modifiers: cmdKey | shiftKey),
        29: Shortcut(keyCode: kVK_ANSI_3, modifiers: cmdKey | shiftKey | controlKey),
        30: Shortcut(keyCode: kVK_ANSI_4, modifiers: cmdKey | shiftKey),
        31: Shortcut(keyCode: kVK_ANSI_4, modifiers: cmdKey | shiftKey | controlKey),
        184: Shortcut(keyCode: kVK_ANSI_5, modifiers: cmdKey | shiftKey),
    ]

    static func enabledEntries() -> [Entry] {
        CFPreferencesAppSynchronize(domain)
        let all = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain) as? [String: Any] ?? [:]
        var result: [Entry] = []
        var seen = Set<Int>()
        for (key, value) in all {
            guard let id = Int(key), let entry = value as? [String: Any] else { continue }
            seen.insert(id)
            guard (entry["enabled"] as? NSNumber)?.boolValue == true,
                  let value = entry["value"] as? [String: Any],
                  let params = value["parameters"] as? [NSNumber], params.count >= 3,
                  params[1].intValue != 65535 else { continue }
            let shortcut = Shortcut(keyCode: params[1].intValue, cocoaModifiers: params[2].intValue)
            result.append(Entry(id: id, name: names[id] ?? "a macOS shortcut", shortcut: shortcut))
        }
        for (id, shortcut) in screenshotDefaults where !seen.contains(id) {
            result.append(Entry(id: id, name: names[id] ?? "Screenshot", shortcut: shortcut))
        }
        return result
    }

    /// The macOS shortcut that already uses these keys, if any.
    static func conflict(with shortcut: Shortcut) -> Entry? {
        enabledEntries().first {
            $0.shortcut.keyCode == shortcut.keyCode && $0.shortcut.modifiers == shortcut.modifiers
        }
    }

    static func enabledScreenshotShortcuts() -> [Entry] {
        enabledEntries()
            .filter { screenshotIDs.contains($0.id) }
            .sorted { screenshotIDs.firstIndex(of: $0.id)! < screenshotIDs.firstIndex(of: $1.id)! }
    }

    static func openKeyboardShortcutsSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts",
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.keyboard?Shortcuts",
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }
}
