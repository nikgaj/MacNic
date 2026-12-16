import SwiftUI
import Combine

/// Every toggleable module in MacNic.
enum Feature: String, CaseIterable, Identifiable {
    case systemMonitor
    case screenshots
    case clipboard
    case mouse
    case displays
    case hiddenIcons
    case nowPlaying
    case workspaces
    case quickTools

    var id: String { rawValue }

    var title: String {
        switch self {
        case .systemMonitor: return "System Monitor"
        case .screenshots: return "Screenshots"
        case .clipboard: return "Clipboard"
        case .mouse: return "Mouse & Trackpad"
        case .displays: return "Displays"
        case .hiddenIcons: return "Hidden Icons"
        case .nowPlaying: return "Now Playing"
        case .workspaces: return "Workspaces"
        case .quickTools: return "Quick Tools"
        }
    }

    var systemImage: String {
        switch self {
        case .systemMonitor: return "cpu"
        case .screenshots: return "camera.viewfinder"
        case .clipboard: return "doc.on.clipboard"
        case .mouse: return "computermouse"
        case .displays: return "display"
        case .hiddenIcons: return "eye.slash"
        case .nowPlaying: return "music.note"
        case .workspaces: return "rectangle.3.group"
        case .quickTools: return "switch.2"
        }
    }

    var summary: String {
        switch self {
        case .systemMonitor: return "CPU, memory, network and disk stats in the menu bar."
        case .screenshots: return "Capture to clipboard, annotate, copy text from the screen and pick colors."
        case .clipboard: return "Searchable clipboard history with a global hotkey."
        case .mouse: return "Per-device scroll direction, acceleration and smooth scrolling."
        case .displays: return "Dark mode, resolutions, HiDPI modes and external display brightness."
        case .hiddenIcons: return "Tuck menu bar icons away behind an arrow."
        case .nowPlaying: return "A music player for Spotify and Apple Music around the notch."
        case .workspaces: return "Open a set of apps and put their windows in place, with one click or a shortcut."
        case .quickTools: return "Keep your Mac awake, mute the microphone and hide desktop icons."
        }
    }

    /// Whether a feature is on for a fresh install.
    var enabledByDefault: Bool {
        [.systemMonitor, .screenshots, .clipboard, .displays].contains(self)
    }

    /// Optional additions, listed in their own sidebar section.
    var isExtra: Bool { [.hiddenIcons, .nowPlaying, .workspaces, .quickTools].contains(self) }

    var defaultsKey: String { "feature.\(rawValue).enabled" }
}

/// Owns the enabled/disabled state of every feature and persists it.
final class FeatureManager: ObservableObject {
    @Published private(set) var enabled: Set<Feature>

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var set = Set<Feature>()
        for feature in Feature.allCases {
            let on = defaults.object(forKey: feature.defaultsKey) as? Bool ?? feature.enabledByDefault
            if on { set.insert(feature) }
        }
        enabled = set
    }

    func isEnabled(_ feature: Feature) -> Bool {
        enabled.contains(feature)
    }

    func setEnabled(_ feature: Feature, _ on: Bool) {
        if on { enabled.insert(feature) } else { enabled.remove(feature) }
        defaults.set(on, forKey: feature.defaultsKey)
    }

    /// Every feature back to its first-launch on/off state.
    func resetToDefaults() {
        for feature in Feature.allCases {
            defaults.removeObject(forKey: feature.defaultsKey)
        }
        enabled = Set(Feature.allCases.filter(\.enabledByDefault))
    }

    func binding(for feature: Feature) -> Binding<Bool> {
        Binding(
            get: { self.isEnabled(feature) },
            set: { self.setEnabled(feature, $0) }
        )
    }
}
