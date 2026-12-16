import SwiftUI

struct QuickToolsView: View {
    @EnvironmentObject private var service: QuickToolsService
    @AppStorage(QuickToolsPrefs.keepDisplayOn) private var keepDisplayOn = true

    var body: some View {
        Form {
            Section {
                Toggle("Keep awake", isOn: Binding(get: { service.isAwake }, set: service.setAwake))
                AwakeDurationPicker(title: "For")
                Toggle("Keep the screen on too", isOn: $keepDisplayOn)
                    .onChange(of: keepDisplayOn) { _ in if service.isAwake { service.setAwake(true) } }
                ShortcutRecorder(action: .toggleAwake)
            } header: {
                Text("Keep awake")
            } footer: {
                Text(service.isAwake ? "Staying awake \(service.awakeDescription). Closing a MacBook's lid can still put it to sleep."
                                     : "Stops your Mac from going to sleep by itself. Closing a MacBook's lid can still put it to sleep.")
            }
            Section {
                Toggle("Mute microphone", isOn: Binding(get: { service.isMicMuted }, set: service.setMicMuted))
                ShortcutRecorder(action: .toggleMicrophone)
            } header: {
                Text("Microphone")
            } footer: {
                Text("Mutes every connected microphone for all apps. While it's off, a red icon in the menu bar reminds you. It turns back on when MacNic quits.")
            }
            if QuickToolsService.canHideDesktopIcons {
                Section {
                    Toggle("Hide desktop icons", isOn: Binding(get: { service.desktopIconsHidden }, set: service.setDesktopIconsHidden))
                    ShortcutRecorder(action: .toggleDesktopIcons)
                } header: {
                    Text("Desktop")
                } footer: {
                    Text("Your files stay where they are. They're still in the Desktop folder in Finder.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Feature.quickTools.title)
        .onAppear(perform: service.refreshDesktopIcons)
    }
}

/// How long to stay awake. Changing it while awake starts over with the new time.
struct AwakeDurationPicker: View {
    let title: String
    @ObservedObject private var service = AppModel.shared.quickTools
    @AppStorage(QuickToolsPrefs.awakeMinutes) private var minutes = 60

    var body: some View {
        Picker(title, selection: $minutes) {
            Text("30 minutes").tag(30)
            Text("1 hour").tag(60)
            Text("2 hours").tag(120)
            Text("4 hours").tag(240)
            Text("Until turned off").tag(0)
        }
        .onChange(of: minutes) { _ in if service.isAwake { service.setAwake(true) } }
    }
}

/// The switches in the menu bar panels.
struct QuickToolsRows: View {
    @ObservedObject private var service = AppModel.shared.quickTools

    var body: some View {
        VStack(spacing: 8) {
            row("Keep awake", icon: service.isAwake ? "cup.and.saucer.fill" : "cup.and.saucer",
                isOn: Binding(get: { service.isAwake }, set: service.setAwake)) {
                AwakeDurationPicker(title: "Keep awake for")
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
            }
            row("Mute microphone", icon: service.isMicMuted ? "mic.slash.fill" : "mic",
                isOn: Binding(get: { service.isMicMuted }, set: service.setMicMuted)) { EmptyView() }
            if QuickToolsService.canHideDesktopIcons {
                row("Hide desktop icons", icon: "menubar.dock.rectangle",
                    isOn: Binding(get: { service.desktopIconsHidden }, set: service.setDesktopIconsHidden)) { EmptyView() }
            }
        }
        .onAppear(perform: service.refreshDesktopIcons)
    }

    private func row<Extra: View>(_ title: String, icon: String, isOn: Binding<Bool>, @ViewBuilder extra: () -> Extra) -> some View {
        HStack {
            Label { Text(title) } icon: { Image(systemName: icon).frame(width: 18) }
            Spacer()
            extra()
            Toggle(title, isOn: isOn)
                .toggleStyle(.pilotPlain)
                .labelsHidden()
                .accessibilityLabel(title)
        }
    }
}
