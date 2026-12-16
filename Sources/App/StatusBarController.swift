import AppKit
import SwiftUI
import Combine

/// Owns MacNic's menu bar items: one per stat (or one combined item), plus the clipboard and app icons.
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let model: AppModel
    private let store = MenuBarConfigStore.shared
    private var items: [String: NSStatusItem] = [:]
    private var layoutKey = ""
    /// What each item last displayed, to skip redrawing when nothing changed.
    private var lastSignature: [String: String] = [:]
    private var configStamp = 0
    private var popover: NSPopover?
    private var popoverKey: String?
    private var outsideClickMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    private static let appKey = "app"
    private static let combinedKey = "combined"
    private static let clipboardKey = "clipboard"

    init(model: AppModel) {
        self.model = model
        super.init()

        // Layout changes (features, config) rebuild items; stat updates only redraw them.
        Publishers.CombineLatest(model.features.$enabled, store.$config)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                self?.configStamp += 1
                self?.refresh()
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .map { _ in UserDefaults.standard.bool(forKey: ClipboardPrefs.showInMenuBar) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
        model.systemMonitor.$snapshot
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    // MARK: Items

    private func refresh() {
        let keys = desiredKeys()
        // Items are placed differently while the hidden icons feature is on.
        let key = keys.joined(separator: ",") + (model.features.isEnabled(.hiddenIcons) ? "|hiding" : "")
        if key != layoutKey {
            layoutKey = key
            rebuild(keys)
        }
        redraw()
    }

    /// Item keys, left to right.
    private func desiredKeys() -> [String] {
        let config = store.config
        let data = MenuBarData(monitor: model.systemMonitor)
        var keys: [String] = []
        let monitorOn = model.features.isEnabled(.systemMonitor)
        if monitorOn {
            let visible = config.visibleModules.filter(data.isAvailable)
            switch config.layout {
            case .separate: keys += visible.map(\.rawValue)
            case .combined: if !visible.isEmpty { keys.append(Self.combinedKey) }
            }
        }
        // The combined item already contains the app's actions; otherwise show the app icon when asked,
        // and always when nothing else is in the menu bar.
        let needsAppIcon = keys.isEmpty || (config.layout == .separate && config.showAppIcon)
        if model.features.isEnabled(.clipboard), UserDefaults.standard.bool(forKey: ClipboardPrefs.showInMenuBar) {
            keys.append(Self.clipboardKey)
        }
        if needsAppIcon { keys.append(Self.appKey) }
        return keys
    }

    private func rebuild(_ keys: [String]) {
        closePopover()
        for item in items.values { NSStatusBar.system.removeStatusItem(item) }
        items.removeAll()
        lastSignature.removeAll()
        // macOS remembers where items were dragged; forget it so our order wins.
        MenuBarPosition.clearStats()
        let hidingIcons = model.features.isEnabled(.hiddenIcons)

        // New status items appear to the left of existing ones, so create from right to left.
        for key in keys.reversed() {
            // Keep MacNic's own items on the visible side of the hidden icons divider.
            let name = "MacPilot.stat.\(key)"
            if hidingIcons { MenuBarPosition.set(0, for: name) }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            if hidingIcons { item.autosaveName = name }
            item.button?.target = self
            item.button?.action = #selector(clicked(_:))
            item.button?.identifier = NSUserInterfaceItemIdentifier(key)
            item.button?.imagePosition = .imageOnly
            items[key] = item
        }
    }

    private func redraw() {
        let config = store.config
        let data = MenuBarData(monitor: model.systemMonitor)
        let appearance = config.colorMode == .colored ? (MenuBarStatsView.menuBarIsDark ? "dark" : "light") : ""
        for (key, item) in items {
            let modules = key == Self.combinedKey ? config.visibleModules : MenuBarModule(rawValue: key).map { [$0] } ?? []
            let signature = "\(configStamp)|\(appearance)|" + modules.map { data.signature(for: $0, config: config) }.joined(separator: "/")
            if lastSignature[key] == signature, item.button?.image != nil { continue }
            lastSignature[key] = signature

            let image: NSImage?
            switch key {
            case Self.appKey:
                image = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: "MacNic")
                image?.isTemplate = true
            case Self.clipboardKey:
                image = NSImage(systemSymbolName: Feature.clipboard.systemImage, accessibilityDescription: "Clipboard history")
                image?.isTemplate = true
            case Self.combinedKey:
                image = MenuBarStatsView.renderImage(config: config, data: data)
            default:
                guard let module = MenuBarModule(rawValue: key) else { continue }
                image = MenuBarStatsView.renderImage(config: config.only(module), data: data)
            }
            item.button?.image = image
        }
    }

    // MARK: Popovers

    @objc private func clicked(_ sender: NSStatusBarButton) {
        guard let key = sender.identifier?.rawValue else { return }
        if popover?.isShown == true {
            let sameItem = popoverKey == key
            closePopover()
            if sameItem { return }
        }
        show(key: key, from: sender)
    }

    private func show(key: String, from button: NSStatusBarButton) {
        let content: AnyView
        if let module = MenuBarModule(rawValue: key) {
            content = AnyView(ModuleDetailView(module: module)
                .environmentObject(model.systemMonitor))
        } else if key == Self.clipboardKey {
            content = AnyView(ClipboardMenuPanel(close: { [weak self] in self?.closePopover() })
                .environmentObject(model.clipboard))
        } else if key == Self.appKey {
            content = AnyView(AppPanel(close: { [weak self] in self?.closePopover() })
                .environmentObject(model.features)
                .environmentObject(model.screenshots)
                .environmentObject(model.displays))
        } else {
            content = AnyView(MenuBarPanel()
                .environmentObject(model.features)
                .environmentObject(model.systemMonitor)
                .environmentObject(model.screenshots)
                .environmentObject(model.displays))
        }

        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: content)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        self.popover = popover
        popoverKey = key

        // Close when clicking anywhere else, without activating MacNic (which would raise its window).
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePopover()
        }
    }

    func closePopover() {
        popover?.performClose(nil)
        popover = nil
        popoverKey = nil
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    func popoverDidClose(_ notification: Notification) {
        if (notification.object as? NSPopover) === popover { closePopover() }
    }
}
