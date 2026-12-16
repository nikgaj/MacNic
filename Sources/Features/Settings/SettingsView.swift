import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject private var menuBar = MenuBarConfigStore.shared
    @EnvironmentObject private var features: FeatureManager
    @AppStorage(ClipboardPrefs.showInMenuBar) private var showClipboard = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch MacNic at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }

            UpdateSection()

            Section("Menu bar") {
                ColorfulModeToggle(isOn: $menuBar.config.isColorful)
                Toggle("Show clipboard icon", isOn: $showClipboard)
                    .disabled(!features.isEnabled(.clipboard))
                    .help("Opens your clipboard history. Needs the Clipboard feature to be on.")
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reset all settings")
                        Text("Every feature back to its defaults. Your clipboard history is kept. You'll be asked to confirm.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset All Settings…") {
                        SettingsReset.confirmAndResetAll()
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            } header: {
                Text("Reset")
            }

            SupportSection()

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Uninstall MacNic")
                        Text("Removes the app, its permissions, login item and data. You'll be asked to confirm.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Uninstall…", role: .destructive) { Uninstaller.run() }
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Uninstall")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
    }
}
