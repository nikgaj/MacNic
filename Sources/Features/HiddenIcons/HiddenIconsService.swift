import AppKit

enum HiddenIconsPrefs {
    /// Seconds before icons hide again; 0 means never.
    static let autoHide = "hiddenIcons.autoHide"
    static let showOnHover = "hiddenIcons.showOnHover"
    /// Where the divider was, as the distance from the right edge of the screen.
    static let dividerPosition = "hiddenIcons.dividerPosition"
    /// Set once the user has hidden icons for the first time.
    static let used = "hiddenIcons.used"
}

/// Remembered menu bar positions. macOS sorts icons by this value (0 is furthest right);
/// icons that don't have one go to the left of all icons that do.
enum MenuBarPosition {
    private static let prefix = "NSStatusItem Preferred Position "
    static let hiddenIconsPrefix = "MacPilot.hiddenIcons."

    static func set(_ value: Double, for name: String) {
        UserDefaults.standard.set(value, forKey: prefix + name)
    }

    /// Forgets all of MacPilot's positions except those of the hidden icons feature.
    static func clearStats() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys
        where key.hasPrefix(prefix) && !key.hasPrefix(prefix + hiddenIconsPrefix) {
            defaults.removeObject(forKey: key)
        }
    }
}

/// Hides menu bar icons behind an arrow. Icons left of the divider are hidden by making the divider
/// so wide that they slide off the screen. When MacPilot quits, every icon comes back by itself.
final class HiddenIconsService: NSObject, ObservableObject {
    @Published private(set) var isHidden = false

    private var arrow: NSStatusItem?
    private var divider: NSStatusItem?
    private var hideTimer: Timer?
    private var hoverMonitors: [Any] = []
    private var hoverTimer: Timer?
    private var shownByHover = false
    private var observers: [NSObjectProtocol] = []

    private static let arrowName = MenuBarPosition.hiddenIconsPrefix + "arrow"
    private static let dividerName = MenuBarPosition.hiddenIconsPrefix + "divider"
    private static let dividerWidth: CGFloat = 12
    /// Wider than any screen; macOS allows about 5000 at most.
    private static let hidingWidth: CGFloat = 5000

    private let defaults = UserDefaults.standard

    override init() {
        super.init()
        defaults.register(defaults: [
            HiddenIconsPrefs.autoHide: 10.0,
            HiddenIconsPrefs.showOnHover: false,
        ])
    }

    // MARK: Lifecycle

    func start() {
        guard arrow == nil else { return }
        createItems()
        ShortcutCenter.shared.setHandler(.toggleHiddenIcons) { [weak self] in self?.toggle() }
        observers = [
            NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.updateHoverMonitor()
            },
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                self?.savePosition()
            },
        ]
        updateHoverMonitor()

        // The first time, leave everything visible so the icons can be arranged.
        if defaults.bool(forKey: HiddenIconsPrefs.used) {
            // Give macOS a moment to place the items first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.hide() }
        }
    }

    func stop() {
        guard arrow != nil else { return }
        savePosition()
        ShortcutCenter.shared.setHandler(.toggleHiddenIcons, nil)
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        removeHoverMonitor()
        hideTimer?.invalidate()
        hideTimer = nil
        removeItems()
        isHidden = false
    }

    /// Default settings, with every icon visible and the divider back in its first position.
    func resetToDefaults() {
        let wasRunning = arrow != nil
        stop()
        [HiddenIconsPrefs.autoHide, HiddenIconsPrefs.showOnHover, HiddenIconsPrefs.dividerPosition, HiddenIconsPrefs.used]
            .forEach(defaults.removeObject(forKey:))
        if wasRunning { start() }
    }

    // MARK: Items

    private func createItems() {
        // MacPilot's stats use 0, so the arrow sits just left of them.
        MenuBarPosition.set(1, for: Self.arrowName)
        let arrow = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        arrow.autosaveName = Self.arrowName
        arrow.button?.target = self
        arrow.button?.action = #selector(arrowClicked)
        arrow.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        self.arrow = arrow

        let saved = defaults.object(forKey: HiddenIconsPrefs.dividerPosition) as? Double
        MenuBarPosition.set(saved ?? 10_000, for: Self.dividerName)
        let divider = NSStatusBar.system.statusItem(withLength: Self.dividerWidth)
        divider.autosaveName = Self.dividerName
        divider.button?.toolTip = "Icons to the left of this line get hidden. Hold ⌘ and drag icons to move them."
        self.divider = divider
        updateImages()
    }

    private func removeItems() {
        for item in [divider, arrow].compactMap({ $0 }) { NSStatusBar.system.removeStatusItem(item) }
        divider = nil
        arrow = nil
    }

    private func updateImages() {
        let symbol = isHidden ? "chevron.left" : "chevron.right"
        let label = isHidden ? "Show hidden menu bar icons" : "Hide menu bar icons"
        arrow?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        arrow?.button?.toolTip = label
        divider?.button?.image = isHidden ? nil : Self.dividerImage
        divider?.button?.isEnabled = !isHidden
    }

    private static let dividerImage: NSImage = {
        let image = NSImage(size: NSSize(width: 2, height: 16), flipped: false) { rect in
            NSColor.black.withAlphaComponent(0.5).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    /// The divider's right edge doesn't move when it widens, so this works in both states.
    private func savePosition() {
        guard let frame = divider?.button?.window?.frame, frame.width > 0,
              let screen = NSScreen.screens.first(where: { $0.frame.minX < frame.maxX && frame.maxX <= $0.frame.maxX && $0.frame.minY <= frame.minY && frame.minY < $0.frame.maxY })
        else { return }
        defaults.set(Double(screen.frame.maxX - frame.maxX), forKey: HiddenIconsPrefs.dividerPosition)
    }

    // MARK: Showing and hiding

    func toggle() {
        isHidden ? show() : hide()
    }

    func show() {
        guard let divider, isHidden else { return }
        isHidden = false
        divider.length = Self.dividerWidth
        updateImages()
        scheduleHide()
    }

    func hide() {
        hideTimer?.invalidate()
        hideTimer = nil
        shownByHover = false
        guard !isHidden, arrow != nil else { return }
        // If the arrow was dragged left of the divider it would disappear too, so put both back first.
        if let arrowFrame = arrow?.button?.window?.frame, let dividerFrame = divider?.button?.window?.frame,
           arrowFrame.minX < dividerFrame.minX {
            defaults.removeObject(forKey: HiddenIconsPrefs.dividerPosition)
            removeItems()
            createItems()
        } else {
            savePosition()
        }
        defaults.set(true, forKey: HiddenIconsPrefs.used)
        isHidden = true
        divider?.length = Self.hidingWidth
        updateImages()
    }

    private func scheduleHide(after seconds: Double? = nil) {
        hideTimer?.invalidate()
        hideTimer = nil
        let delay = seconds ?? defaults.double(forKey: HiddenIconsPrefs.autoHide)
        guard delay > 0 else { return }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            // Don't pull icons away while they're being used.
            if Self.mouseIsInMenuBar || Self.menuIsOpen {
                self.scheduleHide(after: 1)
            } else {
                self.hide()
            }
        }
        timer.tolerance = min(1, delay * 0.2)
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    private static var mouseIsInMenuBar: Bool {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.contains { screen in
            let height = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
            return screen.frame.minX <= mouse.x && mouse.x <= screen.frame.maxX
                && mouse.y >= screen.frame.maxY - height && mouse.y <= screen.frame.maxY + 1
        }
    }

    private static var menuIsOpen: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return windows.contains { $0[kCGWindowLayer as String] as? Int == menuLevel }
    }

    // MARK: Show on hover

    private func updateHoverMonitor() {
        guard defaults.bool(forKey: HiddenIconsPrefs.showOnHover) else {
            removeHoverMonitor()
            return
        }
        guard hoverMonitors.isEmpty else { return }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in self?.mouseMoved() }) {
            hoverMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            self?.mouseMoved()
            return event
        }) {
            hoverMonitors.append(monitor)
        }
    }

    private func removeHoverMonitor() {
        hoverMonitors.forEach(NSEvent.removeMonitor)
        hoverMonitors = []
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    private func mouseMoved() {
        let inside = Self.mouseIsInMenuBar
        if inside, isHidden, hoverTimer == nil {
            // Wait briefly, so passing through the menu bar doesn't show everything.
            let timer = Timer(timeInterval: 0.25, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.hoverTimer = nil
                guard self.isHidden, Self.mouseIsInMenuBar else { return }
                self.show()
                self.shownByHover = true
                self.hideTimer?.invalidate()
                self.hideTimer = nil
            }
            RunLoop.main.add(timer, forMode: .common)
            hoverTimer = timer
        } else if !inside, shownByHover {
            shownByHover = false
            scheduleHide(after: 1)
        }
    }

    // MARK: Arrow

    @objc private func arrowClicked() {
        guard let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) else {
            toggle()
            return
        }
        let menu = NSMenu()
        menu.addItem(withTitle: isHidden ? "Show Hidden Icons" : "Hide Icons", action: #selector(menuToggle), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Hidden Icons Settings…", action: #selector(menuSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Turn Off", action: #selector(menuTurnOff), keyEquivalent: "").target = self
        if let button = arrow?.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
        }
    }

    @objc private func menuToggle() { toggle() }
    @objc private func menuSettings() { AppWindows.showMain(page: .feature(.hiddenIcons)) }
    @objc private func menuTurnOff() { AppModel.shared.features.setEnabled(.hiddenIcons, false) }
}
