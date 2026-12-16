import SwiftUI

/// Panel that drops down from the menu bar item.
struct MenuBarPanel: View {
    @EnvironmentObject private var features: FeatureManager
    @EnvironmentObject private var monitor: SystemMonitor
    @EnvironmentObject private var screenshots: ScreenshotService
    @EnvironmentObject private var displays: DisplayService
    @ObservedObject private var shortcuts = ShortcutCenter.shared
    @ObservedObject private var workspaces = AppModel.shared.workspaces

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            if features.isEnabled(.systemMonitor) {
                let s = monitor.snapshot
                PanelRow(label: "CPU", value: StatFormat.percent(s.cpuUsage), progress: s.cpuUsage)
                if let gpu = s.gpuUsage {
                    PanelRow(label: "GPU", value: StatFormat.percent(gpu), progress: gpu)
                }
                PanelRow(label: "Memory", value: "\(StatFormat.bytes(s.memoryUsed)) / \(StatFormat.bytes(s.memoryTotal))", progress: s.memoryUsage)
                PanelRow(label: "Disk", value: "\(StatFormat.bytes(s.diskUsed)) / \(StatFormat.bytes(s.diskTotal))", progress: s.diskUsage)
                if let battery = s.battery {
                    PanelRow(label: "Battery",
                             value: StatFormat.percent(battery.level) + (battery.isCharging ? " · charging" : battery.onAC ? " · on power" : ""),
                             progress: battery.level)
                }
                HStack {
                    Text("Network").foregroundStyle(.secondary)
                    Spacer()
                    (Text("↓ \(StatFormat.rate(s.networkIn))   ").foregroundColor(MenuBarColors.download)
                        + Text("↑ \(StatFormat.rate(s.networkOut))").foregroundColor(MenuBarColors.upload)).monospacedDigit()
                }
                Divider()
            }

            if features.isEnabled(.displays), !displays.displays.isEmpty {
                ForEach(displays.displays) { display in
                    BrightnessSlider(display: display, compact: true)
                }
                Divider()
            }

            if features.isEnabled(.screenshots) {
                MenuRow(title: "Capture Area", shortcut: shortcuts.shortcut(for: .captureArea)) { screenshots.capture(.area) }
                MenuRow(title: "Capture Window", shortcut: shortcuts.shortcut(for: .captureWindow)) { screenshots.capture(.window) }
                MenuRow(title: "Capture Full Screen", shortcut: shortcuts.shortcut(for: .captureFullScreen)) { screenshots.capture(.fullScreen) }
                MenuRow(title: "Copy Text from Screen", shortcut: shortcuts.shortcut(for: .captureText)) { screenshots.capture(.text) }
                MenuRow(title: "Pick Color", shortcut: shortcuts.shortcut(for: .pickColor)) { screenshots.pickColor() }
                Divider()
            }

            if features.isEnabled(.workspaces), !workspaces.items.isEmpty {
                ForEach(workspaces.items) { workspace in
                    MenuRow(title: "Open \(workspace.name)", shortcut: shortcuts.shortcut(for: .workspace(workspace.id))) { workspaces.open(workspace) }
                }
                Divider()
            }

            if features.isEnabled(.quickTools) { QuickToolsRows() }
            DarkModeRow()
            Divider()

            Button("Open MacNic…") {
                AppWindows.showMain()
            }
            Button("Quit MacNic") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.plain)
        .padding(Spacing.medium)
        .frame(width: 300)
    }
}

private struct PanelRow: View {
    let label: String
    let value: String
    let progress: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).foregroundStyle(.secondary)
                Spacer()
                Text(value).monospacedDigit()
            }
            ProgressView(value: min(max(progress, 0), 1))
        }
    }
}

private struct MenuRow: View {
    let title: String
    let shortcut: Shortcut?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if let shortcut {
                    Text(shortcut.display).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .contentShape(Rectangle())
        }
    }
}
