import SwiftUI
import Combine

/// Root object: wires feature toggles to the services that implement them.
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let features = FeatureManager()
    let systemMonitor = SystemMonitor()
    let screenshots = ScreenshotService()
    let clipboard = ClipboardService()
    let mouse = MouseService()
    let displays = DisplayService()
    let hiddenIcons = HiddenIconsService()
    let nowPlaying = NowPlayingService()
    let workspaces = WorkspaceService()
    let quickTools = QuickToolsService()

    private var cancellables = Set<AnyCancellable>()

    private init() {
        // Works whichever features are on.
        ShortcutCenter.shared.setHandler(.toggleDarkMode) { DarkMode.shared.toggle() }

        MenuBarConfigStore.shared.$config
            .map(\.updateInterval)
            .removeDuplicates()
            .sink { [weak self] seconds in self?.systemMonitor.setInterval(seconds) }
            .store(in: &cancellables)

        systemMonitor.$snapshot
            .map(\.battery)
            .sink { battery in ChargeLimitMonitor.shared.check(battery: battery) }
            .store(in: &cancellables)

        features.$enabled
            .removeDuplicates()
            .sink { [weak self] enabled in self?.apply(enabled) }
            .store(in: &cancellables)
    }

    private func apply(_ enabled: Set<Feature>) {
        if enabled.contains(.systemMonitor) {
            systemMonitor.start()
        } else {
            systemMonitor.stop()
        }
        if enabled.contains(.screenshots) {
            screenshots.start()
        } else {
            screenshots.stop()
        }
        if enabled.contains(.clipboard) {
            clipboard.start()
        } else {
            clipboard.stop()
        }
        if enabled.contains(.mouse) {
            mouse.start()
        } else {
            mouse.stop()
        }
        if enabled.contains(.displays) {
            displays.start()
        } else {
            displays.stop()
        }
        if enabled.contains(.hiddenIcons) {
            hiddenIcons.start()
        } else {
            hiddenIcons.stop()
        }
        if enabled.contains(.nowPlaying) {
            nowPlaying.start()
        } else {
            nowPlaying.stop()
        }
        if enabled.contains(.workspaces) {
            workspaces.start()
        } else {
            workspaces.stop()
        }
        if enabled.contains(.quickTools) {
            quickTools.start()
        } else {
            quickTools.stop()
        }
    }
}
