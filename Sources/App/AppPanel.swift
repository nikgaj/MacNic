import SwiftUI

/// The panel that opens from the MacNic icon, laid out like Control Center. The clipboard has its
/// own menu bar icon. Only features that are on show up here.
struct AppPanel: View {
    let close: () -> Void

    @EnvironmentObject private var features: FeatureManager
    @EnvironmentObject private var screenshots: ScreenshotService
    @EnvironmentObject private var displays: DisplayService
    @ObservedObject private var shortcuts = ShortcutCenter.shared

    var body: some View {
        VStack(spacing: ControlStyle.spacing) {
            SwitchTiles(showsQuickTools: features.isEnabled(.quickTools))
            if features.isEnabled(.nowPlaying) { PlayerTile() }
            if features.isEnabled(.displays) {
                ForEach(displays.displays) { DisplayTile(display: $0) }
            }
            if features.isEnabled(.screenshots) { screenshotTile }
            if features.isEnabled(.workspaces) { WorkspacesTile(close: close) }
            UpdateNotice()
            footer
        }
        .padding(12)
        .frame(width: ControlStyle.width)
    }

    private var screenshotTile: some View {
        HStack(alignment: .top, spacing: 0) {
            capture("Area", "rectangle.dashed", .captureArea) { screenshots.capture(.area) }
            capture("Window", "macwindow", .captureWindow) { screenshots.capture(.window) }
            capture("Screen", "display", .captureFullScreen) { screenshots.capture(.fullScreen) }
            capture("Text", "text.viewfinder", .captureText) { screenshots.capture(.text) }
            capture("Color", "eyedropper", .pickColor) { screenshots.pickColor() }
        }
        .controlTile()
    }

    private func capture(_ title: String, _ symbol: String, _ action: ShortcutAction, run: @escaping () -> Void) -> some View {
        ControlAction(title: title, symbol: symbol,
                      help: [action.title, shortcuts.shortcut(for: action)?.display].compactMap { $0 }.joined(separator: "  ")) {
            close()
            run()
        }
    }

    private var footer: some View {
        HStack {
            footerButton("Open MacNic", symbol: "gearshape.fill") {
                close()
                AppWindows.showMain()
            }
            Spacer()
            footerButton("Quit", symbol: "power") { NSApp.terminate(nil) }
        }
        .padding(.horizontal, 4)
    }

    private func footerButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tiles

private struct SwitchTiles: View {
    let showsQuickTools: Bool
    @ObservedObject private var tools = AppModel.shared.quickTools
    @ObservedObject private var darkMode = DarkMode.shared

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: ControlStyle.spacing), count: showsQuickTools ? 2 : 1)
        LazyVGrid(columns: columns, spacing: ControlStyle.spacing) {
            if showsQuickTools {
                ControlToggle(title: "Awake", state: awakeState, symbol: "cup.and.saucer.fill", color: .orange,
                              isOn: Binding(get: { tools.isAwake }, set: tools.setAwake)) {
                    Menu {
                        AwakeDurationPicker(title: "Keep awake for").pickerStyle(.inline)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 24, height: 24)
                            .background(Color.primary.opacity(0.1), in: Circle())
                            // The whole right end of the tile, not just the arrow.
                            .frame(width: 40, height: 46)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .help("Choose how long")
                }
                .help("Keep your Mac from going to sleep")
                ControlToggle(title: "Microphone", state: tools.isMicMuted ? "Muted" : "On",
                              symbol: tools.isMicMuted ? "mic.slash.fill" : "mic.fill", color: .red,
                              isOn: Binding(get: { tools.isMicMuted }, set: tools.setMicMuted)) { EmptyView() }
                    .help("Mute every microphone, for all apps")
                if QuickToolsService.canHideDesktopIcons {
                    ControlToggle(title: "Desktop Icons", state: tools.desktopIconsHidden ? "Hidden" : "Showing",
                                  symbol: tools.desktopIconsHidden ? "eye.slash.fill" : "eye.fill", color: .teal,
                                  isOn: Binding(get: { tools.desktopIconsHidden }, set: tools.setDesktopIconsHidden)) { EmptyView() }
                }
            }
            if darkMode.isSupported {
                ControlToggle(title: "Dark Mode", state: darkMode.isOn ? "On" : "Off", symbol: "circle.lefthalf.filled", color: .indigo,
                              isOn: darkMode.binding) { EmptyView() }
            }
        }
        .onAppear {
            tools.refreshDesktopIcons()
            darkMode.refresh()
        }
    }

    private var awakeState: String {
        guard tools.isAwake else { return "Off" }
        return tools.awakeUntil.map { "Until " + $0.formatted(date: .omitted, time: .shortened) } ?? "On"
    }
}

private struct PlayerTile: View {
    @ObservedObject private var player = AppModel.shared.nowPlaying

    var body: some View {
        if let track = player.track {
            HStack(spacing: 10) {
                Button(action: player.openPlayer) {
                    HStack(spacing: 10) {
                        artwork
                        VStack(alignment: .leading, spacing: 1) {
                            Text(track.title).font(.system(size: 12, weight: .semibold))
                            Text(track.artist).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(track.player.name)")
                button("backward.fill", "Previous", player.previous)
                button(track.isPlaying ? "pause.fill" : "play.fill", track.isPlaying ? "Pause" : "Play", player.playPause)
                button("forward.fill", "Next", player.next)
            }
            .controlTile()
        }
    }

    @ViewBuilder
    private var artwork: some View {
        Group {
            if let image = player.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.1))
            }
        }
        .frame(width: 38, height: 38)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14)).frame(width: 22, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct DisplayTile: View {
    let display: DisplayInfo
    @EnvironmentObject private var service: DisplayService
    /// Where the text size slider is while it's being dragged.
    @State private var pendingSize: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(display.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            ControlSlider(title: "Brightness", symbol: "sun.max.fill", value: Binding(
                get: { service.brightness[display.id] ?? 1 },
                set: { service.setBrightness($0, for: display.id) }
            ))
            if let current = display.currentMode {
                let textSizes = display.textSizes
                let preview = pendingSize.map { textSizes[index(of: $0, in: textSizes)] } ?? current
                if textSizes.count > 1 {
                    ControlSlider(title: "Text size", symbol: "textformat.size", value: Binding(
                        get: { pendingSize ?? position(of: current, in: textSizes) },
                        set: { pendingSize = $0 }
                    ), steps: textSizes.count) {
                        // Changing on every step would make the screen flicker, so wait for the release.
                        guard let pendingSize else { return }
                        let mode = textSizes[index(of: pendingSize, in: textSizes)]
                        self.pendingSize = nil
                        if mode.width != current.width || mode.height != current.height { service.setMode(mode, for: display.id) }
                    }
                    .help("Text size: drag right for larger text, left for more space")
                }
                HStack(spacing: 6) {
                    ControlMenu(title: "\(preview.width) × \(preview.height)", symbol: "aspectratio") {
                        // Largest first, like the list in System Settings.
                        ForEach(display.sizes.reversed()) { mode in
                            choice(mode.resolutionLabel, mode: mode,
                                   selected: mode.width == current.width && mode.height == current.height)
                        }
                    }
                    .help("Resolution")
                    let rates = display.refreshOptions
                    if rates.count > 1 {
                        ControlMenu(title: current.refreshLabel, symbol: "gauge.with.needle") {
                            ForEach(rates) { mode in
                                choice(mode.refreshLabel, mode: mode, selected: mode.refreshLabel == current.refreshLabel)
                            }
                        }
                        .help("Refresh rate")
                    } else {
                        Text(current.refreshLabel)
                            .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .help("The only refresh rate at this resolution")
                    }
                }
            }
        }
        .controlTile()
    }

    private func position(of mode: DisplayModeOption, in sizes: [DisplayModeOption]) -> Double {
        let index = sizes.firstIndex { $0.width == mode.width && $0.height == mode.height } ?? 0
        return Double(index) / Double(max(sizes.count - 1, 1))
    }

    private func index(of position: Double, in sizes: [DisplayModeOption]) -> Int {
        min(max(Int((position * Double(sizes.count - 1)).rounded()), 0), sizes.count - 1)
    }

    private func choice(_ title: String, mode: DisplayModeOption, selected: Bool) -> some View {
        Button {
            if !selected { service.setMode(mode, for: display.id) }
        } label: {
            if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}

private struct WorkspacesTile: View {
    let close: () -> Void
    @ObservedObject private var service = AppModel.shared.workspaces
    @ObservedObject private var shortcuts = ShortcutCenter.shared

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top), count: 5), spacing: 8) {
            ForEach(service.items) { workspace in
                ControlAction(title: workspace.name, symbol: workspace.icon,
                              help: ["Open " + workspace.apps.map(\.name).joined(separator: ", "),
                                     shortcuts.shortcut(for: .workspace(workspace.id))?.display].compactMap { $0 }.joined(separator: "  ")) {
                    close()
                    service.open(workspace)
                }
            }
            if service.items.isEmpty {
                ControlAction(title: "New", symbol: "plus", help: "Create a workspace") {
                    close()
                    AppWindows.showMain(page: .feature(.workspaces))
                }
            }
        }
        .controlTile()
    }
}
