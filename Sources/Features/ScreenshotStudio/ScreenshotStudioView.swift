import SwiftUI

struct ScreenshotStudioView: View {
    @EnvironmentObject private var service: ScreenshotService

    @AppStorage(ScreenshotPrefs.openEditor) private var openEditor = true
    @AppStorage(ScreenshotPrefs.saveToDisk) private var saveToDisk = false
    @AppStorage(ScreenshotPrefs.saveFolder) private var saveFolder = ScreenshotPrefs.defaultFolder
    @AppStorage(ScreenshotPrefs.colorFormat) private var colorFormat = ColorFormat.hex
    @AppStorage(ScreenshotPrefs.playSound) private var playSound = true

    @State private var hasPermission = ScreenshotService.hasScreenRecordingPermission

    var body: some View {
        Form {
            if !hasPermission {
                Section {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading) {
                            Text("Screen Recording permission needed").fontWeight(.semibold)
                            Text("Without it, captures show only the desktop wallpaper.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Grant…") { ScreenshotService.requestScreenRecordingPermission() }
                        Button("Recheck") { hasPermission = ScreenshotService.hasScreenRecordingPermission }
                    }
                }
            }

            Section("Capture") {
                HStack {
                    Button { service.capture(.area) } label: { Label("Area", systemImage: "rectangle.dashed") }
                    Button { service.capture(.window) } label: { Label("Window", systemImage: "macwindow") }
                    Button { service.capture(.fullScreen) } label: { Label("Full Screen", systemImage: "display") }
                }
                HStack {
                    Button { service.capture(.text) } label: { Label("Copy Text", systemImage: "text.viewfinder") }
                    Button { service.pickColor() } label: { Label("Pick Color", systemImage: "eyedropper") }
                }
                Text("Copy Text reads the words in the area you select, even in pictures and videos. It happens on your Mac; nothing is uploaded.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Copy colors as", selection: $colorFormat) {
                    ForEach(ColorFormat.allCases) { Text($0.title).tag($0) }
                }
                if let error = service.lastError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }

            Section("Shortcuts") {
                ShortcutRecorder(action: .captureArea)
                ShortcutRecorder(action: .captureWindow)
                ShortcutRecorder(action: .captureFullScreen)
                ShortcutRecorder(action: .captureText)
                ShortcutRecorder(action: .pickColor)
                SystemScreenshotShortcutsNote()
            }

            Section("After capture") {
                Text("Every screenshot is copied to the clipboard.").font(.caption).foregroundStyle(.secondary)
                Toggle("Open editor", isOn: $openEditor)
                Toggle("Also save to folder", isOn: $saveToDisk)
                if saveToDisk {
                    HStack {
                        Text(saveFolder).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        Spacer()
                        Button("Choose…", action: chooseFolder)
                    }
                }
                Toggle("Play shutter sound", isOn: $playSound)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Screenshots")
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasPermission = ScreenshotService.hasScreenRecordingPermission
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: saveFolder)
        if panel.runModal() == .OK, let url = panel.url {
            saveFolder = url.path
        }
    }
}
