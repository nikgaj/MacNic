import AppKit
import ApplicationServices

/// Reads and moves other apps' windows through Accessibility.
/// Calls wait for the other app to answer, so use them off the main thread.
enum WindowControl {
    /// How long a busy app may take to answer.
    private static let timeout: Float = 1

    static func app(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        return app
    }

    /// The app's main window. Only windows on the current desktop are visible to us.
    static func mainWindow(of app: AXUIElement, includeMinimized: Bool = false) -> AXUIElement? {
        func usable(_ window: AXUIElement) -> Bool {
            string(window, kAXSubroleAttribute) == kAXStandardWindowSubrole
                && (includeMinimized || !bool(window, kAXMinimizedAttribute))
        }
        if let value = copy(app, kAXMainWindowAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() {
            let main = value as! AXUIElement
            if usable(main) { return main }
        }
        return (copy(app, kAXWindowsAttribute) as? [AXUIElement])?.first(where: usable)
    }

    static func frame(of window: AXUIElement) -> CGRect? {
        guard let position = copy(window, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = copy(window, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin)
        AXValueGetValue(size as! AXValue, .cgSize, &rect.size)
        return rect
    }

    static func move(_ window: AXUIElement, of app: AXUIElement, to rect: CGRect) {
        // Chrome-based apps such as Edge animate and misplace windows while this is on.
        let enhanced = "AXEnhancedUserInterface"
        let wasEnhanced = bool(app, enhanced)
        if wasEnhanced { set(app, enhanced, false) }
        // Size first so it fits, and again because the size can be limited by the screen it came from.
        setSize(window, rect.size)
        setPosition(window, rect.origin)
        setSize(window, rect.size)
        if wasEnhanced { set(app, enhanced, true) }
    }

    static func isFullScreen(_ window: AXUIElement) -> Bool { bool(window, "AXFullScreen") }
    static func leaveFullScreen(_ window: AXUIElement) { set(window, "AXFullScreen", false) }
    static func restoreFromDock(_ window: AXUIElement) { set(window, kAXMinimizedAttribute, false) }

    static func bringToFront(_ window: AXUIElement, of app: AXUIElement) {
        set(app, kAXFrontmostAttribute, true)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    // MARK: Attributes

    private static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        copy(element, attribute) as? String
    }

    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool {
        copy(element, attribute) as? Bool ?? false
    }

    private static func set(_ element: AXUIElement, _ attribute: String, _ value: Bool) {
        AXUIElementSetAttributeValue(element, attribute as CFString, value as CFBoolean)
    }

    private static func setPosition(_ window: AXUIElement, _ point: CGPoint) {
        var point = point
        if let value = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
        }
    }

    private static func setSize(_ window: AXUIElement, _ size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
        }
    }
}
