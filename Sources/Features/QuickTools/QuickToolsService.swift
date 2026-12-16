import AppKit
import IOKit.pwr_mgt

enum QuickToolsPrefs {
    /// Minutes to stay awake; 0 means until turned off.
    static let awakeMinutes = "quickTools.awakeMinutes"
    static let keepDisplayOn = "quickTools.keepDisplayOn"
}

/// Small switches: keep awake, mute the microphone, hide desktop icons.
/// Nothing runs in the background while they're off.
final class QuickToolsService: NSObject, ObservableObject {
    @Published private(set) var isAwake = false
    /// When keeping awake ends, or nil if it lasts until turned off.
    @Published private(set) var awakeUntil: Date?
    @Published private(set) var isMicMuted = false
    @Published private(set) var desktopIconsHidden = false

    private let defaults = UserDefaults.standard
    private let microphones = Microphones()
    private let toast = Toast()
    private var assertion: IOPMAssertionID?
    private var awakeTimer: Timer?
    private var running = false
    private var quitObserver: Any?
    private var awakeItem: NSStatusItem?
    private var micItem: NSStatusItem?
    /// Only undo hiding the desktop icons if it was done here.
    private static let hidIconsKey = "quickTools.hidDesktopIcons"

    override init() {
        super.init()
        defaults.register(defaults: [QuickToolsPrefs.awakeMinutes: 60, QuickToolsPrefs.keepDisplayOn: true])
        microphones.restoreAfterCrash()
    }

    func start() {
        guard !running else { return }
        running = true
        refreshDesktopIcons()
        let shortcuts = ShortcutCenter.shared
        shortcuts.setHandler(.toggleAwake) { [weak self] in
            guard let self else { return }
            self.setAwake(!self.isAwake)
            self.toast.show(self.isAwake ? "Staying awake \(self.awakeDescription)" : "Mac can sleep again",
                            symbol: "cup.and.saucer.fill", color: self.isAwake ? .systemOrange : .secondaryLabelColor)
        }
        shortcuts.setHandler(.toggleMicrophone) { [weak self] in
            guard let self else { return }
            self.setMicMuted(!self.isMicMuted)
        }
        shortcuts.setHandler(.toggleDesktopIcons) { [weak self] in
            guard let self else { return }
            self.refreshDesktopIcons()
            self.setDesktopIconsHidden(!self.desktopIconsHidden)
        }
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.microphones.unmute() }
    }

    func stop() {
        guard running else { return }
        running = false
        [ShortcutAction.toggleAwake, .toggleMicrophone, .toggleDesktopIcons].forEach { ShortcutCenter.shared.setHandler($0, nil) }
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        quitObserver = nil
        setAwake(false)
        if isMicMuted { setMicMuted(false) }
        if defaults.bool(forKey: Self.hidIconsKey) { setDesktopIconsHidden(false) }
    }

    func resetToDefaults() {
        setAwake(false)
        if isMicMuted { setMicMuted(false) }
        if defaults.bool(forKey: Self.hidIconsKey) { setDesktopIconsHidden(false) }
        [QuickToolsPrefs.awakeMinutes, QuickToolsPrefs.keepDisplayOn].forEach(defaults.removeObject(forKey:))
        [ShortcutAction.toggleAwake, .toggleMicrophone, .toggleDesktopIcons].forEach(ShortcutCenter.shared.resetToDefault)
    }

    // MARK: Keep awake

    /// Turning it on again restarts it with the current duration.
    func setAwake(_ on: Bool) {
        awakeTimer?.invalidate()
        awakeTimer = nil
        if let assertion { IOPMAssertionRelease(assertion) }
        assertion = nil
        awakeUntil = nil

        if on {
            let type = defaults.bool(forKey: QuickToolsPrefs.keepDisplayOn)
                ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "MacNic Keep Awake" as CFString, &id) == kIOReturnSuccess {
                assertion = id
                let minutes = defaults.integer(forKey: QuickToolsPrefs.awakeMinutes)
                if minutes > 0 {
                    let end = Date().addingTimeInterval(Double(minutes) * 60)
                    awakeUntil = end
                    let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.setAwake(false) }
                    timer.tolerance = 5
                    RunLoop.main.add(timer, forMode: .common)
                    awakeTimer = timer
                }
            }
        }
        isAwake = assertion != nil
        updateItem(&awakeItem, shown: isAwake, name: "awake", symbol: "cup.and.saucer.fill", color: nil,
                   help: "Keeping your Mac awake \(awakeDescription). Click to stop.", action: #selector(awakeClicked))
    }

    /// E.g. "until 15:30".
    var awakeDescription: String {
        awakeUntil.map { "until " + $0.formatted(date: .omitted, time: .shortened) } ?? "until you turn it off"
    }

    @objc private func awakeClicked() { setAwake(false) }

    // MARK: Microphone

    func setMicMuted(_ muted: Bool) {
        if muted {
            guard microphones.mute() else {
                toast.show("No microphone to mute", symbol: "mic.slash.fill", color: .systemOrange, duration: 2.5)
                return
            }
        } else {
            microphones.unmute()
        }
        isMicMuted = muted
        toast.show(muted ? "Microphone off" : "Microphone on", symbol: muted ? "mic.slash.fill" : "mic.fill",
                   color: muted ? .systemRed : .systemGreen)
        updateItem(&micItem, shown: muted, name: "mic", symbol: "mic.slash.fill", color: .systemRed,
                   help: "Your microphone is off. Click to turn it on.", action: #selector(micClicked))
    }

    @objc private func micClicked() { setMicMuted(false) }

    // MARK: Desktop icons

    /// The setting behind "Show Items: On Desktop" in System Settings, added in macOS 14.
    static var canHideDesktopIcons: Bool {
        if #available(macOS 14, *) { return true }
        return false
    }

    private static let windowManager = "com.apple.WindowManager" as CFString
    private static let hideIconsKey = "StandardHideDesktopIcons" as CFString

    func refreshDesktopIcons() {
        CFPreferencesAppSynchronize(Self.windowManager)
        desktopIconsHidden = CFPreferencesCopyAppValue(Self.hideIconsKey, Self.windowManager) as? Bool ?? false
    }

    func setDesktopIconsHidden(_ hidden: Bool) {
        guard Self.canHideDesktopIcons else { return }
        CFPreferencesSetAppValue(Self.hideIconsKey, hidden as CFBoolean, Self.windowManager)
        CFPreferencesAppSynchronize(Self.windowManager)
        defaults.set(hidden, forKey: Self.hidIconsKey)
        desktopIconsHidden = hidden
    }

    // MARK: Menu bar reminders

    /// A small icon that's there only while something is active, so it isn't forgotten.
    private func updateItem(_ item: inout NSStatusItem?, shown: Bool, name: String, symbol: String, color: NSColor?,
                            help: String, action: Selector) {
        guard shown else {
            if let old = item { NSStatusBar.system.removeStatusItem(old) }
            item = nil
            return
        }
        if item == nil {
            let hidingIcons = AppModel.shared.features.isEnabled(.hiddenIcons)
            let autosave = "MacPilot.stat.\(name)"
            // Keep it on the visible side of the hidden icons divider.
            if hidingIcons { MenuBarPosition.set(0, for: autosave) }
            let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if hidingIcons { new.autosaveName = autosave }
            new.button?.target = self
            new.button?.action = action
            item = new
        }
        var image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
        if let color {
            image = image?.withSymbolConfiguration(.init(paletteColors: [color]))
        }
        image?.isTemplate = color == nil
        item?.button?.image = image
        item?.button?.toolTip = help
    }
}
