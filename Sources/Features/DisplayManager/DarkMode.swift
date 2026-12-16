import AppKit
import SwiftUI

/// Switches the whole Mac between light and dark.
final class DarkMode: ObservableObject {
    static let shared = DarkMode()

    @Published private(set) var isOn = false
    /// macOS is set to switch by itself at sunrise and sunset.
    @Published private(set) var isAutomatic = false

    // The public way is AppleScript, which needs an extra permission, so ask SkyLight directly (private API).
    private typealias GetFn = @convention(c) () -> Bool
    private typealias SetFn = @convention(c) (Bool) -> Void
    private let getFn: GetFn?
    private let setFn: SetFn?
    private var observer: Any?

    var isSupported: Bool { getFn != nil && setFn != nil }

    private init() {
        let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        getFn = dlsym(handle, "SLSGetAppearanceThemeLegacy").map { unsafeBitCast($0, to: GetFn.self) }
        setFn = dlsym(handle, "SLSSetAppearanceThemeLegacy").map { unsafeBitCast($0, to: SetFn.self) }
        refresh()
        // Also fires when it's changed in System Settings or Control Center.
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    func set(_ on: Bool) {
        setFn?(on)
        refresh()
    }

    func toggle() {
        refresh()
        set(!isOn)
    }

    func refresh() {
        isOn = getFn?() ?? false
        isAutomatic = UserDefaults.standard.bool(forKey: "AppleInterfaceStyleSwitchesAutomatically")
    }

    var binding: Binding<Bool> {
        Binding(get: { self.isOn }, set: { self.set($0) })
    }
}

/// The "Appearance" section on the Displays page.
struct DarkModeSection: View {
    @ObservedObject private var darkMode = DarkMode.shared

    var body: some View {
        if darkMode.isSupported {
            Section {
                Toggle("Dark mode", isOn: darkMode.binding)
                ShortcutRecorder(action: .toggleDarkMode)
            } header: {
                Text("Appearance")
            } footer: {
                if darkMode.isAutomatic {
                    Text("macOS is set to switch automatically, so it changes back at the next sunrise or sunset.")
                }
            }
            .onAppear(perform: darkMode.refresh)
        }
    }
}

/// A compact switch for the menu bar panels.
struct DarkModeRow: View {
    @ObservedObject private var darkMode = DarkMode.shared

    var body: some View {
        if darkMode.isSupported {
            HStack {
                Label { Text("Dark mode") } icon: {
                    Image(systemName: darkMode.isOn ? "moon.fill" : "sun.max.fill").frame(width: 18)
                }
                Spacer()
                Toggle("Dark mode", isOn: darkMode.binding)
                    .toggleStyle(.pilotPlain)
                    .labelsHidden()
                    .accessibilityLabel("Dark mode")
            }
            .onAppear(perform: darkMode.refresh)
        }
    }
}
