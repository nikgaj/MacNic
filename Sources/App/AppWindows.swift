import AppKit
import SwiftUI

/// Opens the main window and keeps the Dock icon in step with it:
/// MacPilot shows in the Dock only while one of its windows is open.
enum AppWindows {
    /// Set by the main window's SwiftUI scene, so AppKit code can reopen it.
    static var openMain: (() -> Void)?
    private static var observers: [Any] = []

    /// Posted to switch the main window to a page.
    static let navigateNotification = Notification.Name("MacPilot.navigate")

    /// Opens the main window on a specific page.
    static func showMain(page: SidebarItem) {
        showMain()
        // Give a freshly opened window a moment to appear before switching.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NotificationCenter.default.post(name: navigateNotification, object: page)
        }
    }

    static func showMain() {
        NSApp.setActivationPolicy(.regular)
        if let window = NSApp.windows.first(where: isMainWindow) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openMain?()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    static func startDockPolicy() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification,
            NSWindow.willCloseNotification,
            NSWindow.didMiniaturizeNotification,
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                // Let a closing window finish closing before counting.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { updateDockPolicy() }
            })
        }
        updateDockPolicy()
    }

    static func updateDockPolicy() {
        let hasWindow = NSApp.windows.contains { isAppWindow($0) && ($0.isVisible || $0.isMiniaturized) }
        let policy: NSApplication.ActivationPolicy = hasWindow ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }

    private static func isMainWindow(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue.contains("main") == true && isAppWindow(window)
    }

    /// Regular document-style windows (main window, screenshot editors); not panels, popovers or menu bar items.
    private static func isAppWindow(_ window: NSWindow) -> Bool {
        let className = NSStringFromClass(type(of: window))
        return window.styleMask.contains(.titled)
            && !(window is NSPanel)
            && window.level == .normal
            && !className.contains("Popover")
            && !className.contains("StatusBar")
    }
}

/// Captures SwiftUI's openWindow action for AppWindows.
struct MainWindowHook: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                AppWindows.openMain = { openWindow(id: "main") }
                AppWindows.updateDockPolicy()
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusBar = StatusBarController(model: .shared)
        AppWindows.startDockPolicy()
        UpdateChecker.shared.start()

        // Started at login (or with --background): go straight to the menu bar, no window.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if launchedAtLogin || CommandLine.arguments.contains("--background") {
            DispatchQueue.main.async {
                for window in NSApp.windows where window.identifier?.rawValue.contains("main") == true {
                    window.close()
                }
                AppWindows.updateDockPolicy()
            }
        }
    }

    /// MacPilot keeps running in the menu bar after its window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Clicking the Dock icon (or reopening from Finder) brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { AppWindows.showMain() }
        return true
    }
}
