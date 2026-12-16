import SwiftUI

/// The panel that opens from the MacPilot icon: clipboard history first, everything else under "More".
struct AppPanel: View {
    let close: () -> Void

    @EnvironmentObject private var features: FeatureManager
    @EnvironmentObject private var clipboard: ClipboardService
    @EnvironmentObject private var screenshots: ScreenshotService
    @EnvironmentObject private var displays: DisplayService
    @ObservedObject private var shortcuts = ShortcutCenter.shared
    @AppStorage("panel.showMore") private var showMore = false
    @State private var hovered: UUID?

    private let maxItems = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            clipboardSection
            Divider()
            if features.isEnabled(.workspaces) {
                WorkspacePanelSection(close: close)
                Divider()
            }
            more
            Divider()
            UpdateNotice()
            footer
        }
        .frame(width: 340)
    }

    // MARK: Clipboard

    private var header: some View {
        HStack {
            Label("Clipboard", systemImage: "doc.on.clipboard").font(.headline)
            Spacer()
            if features.isEnabled(.clipboard) {
                Menu {
                    Button("Clear History (Keep Pinned)") { clipboard.clear(keepPinned: true) }
                    Button("Clear Everything, Including Pinned", role: .destructive) { clipboard.clear(keepPinned: false) }
                    Divider()
                    Button("Empty Current Clipboard") { clipboard.emptyPasteboard() }
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(clipboard.items.isEmpty)
                .help("Clear clipboard history")

                Button {
                    close()
                    clipboard.showPanel()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                        Text("Search")
                        if let shortcut = shortcuts.shortcut(for: .clipboardPanel) {
                            Text(shortcut.display).foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.borderless)
                .help("Search all clipboard history")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var clipboardSection: some View {
        if !features.isEnabled(.clipboard) {
            VStack(spacing: 8) {
                Text("Clipboard history is off.").foregroundStyle(.secondary)
                Button("Enable Clipboard") { features.setEnabled(.clipboard, true) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            let items = Array(ClipboardPanelView.filter(clipboard.items, query: "").prefix(maxItems))
            if items.isEmpty {
                Text("Copy something and it shows up here.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(items) { item in
                            ClipRow(item: item, image: clipboard.thumbnail(for: item), selected: hovered == item.id)
                                .contentShape(Rectangle())
                                .onHover { inside in
                                    if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
                                }
                                .onTapGesture {
                                    close()
                                    clipboard.paste(item)
                                }
                                .contextMenu {
                                    Button("Copy") { clipboard.copy(item) }
                                    Button(item.pinned ? "Unpin" : "Pin") { clipboard.togglePin(item) }
                                    Divider()
                                    Button("Delete", role: .destructive) { clipboard.delete(item) }
                                }
                                .help("Click to paste · right-click for more")
                        }
                    }
                    .padding(6)
                }
                .frame(height: min(CGFloat(items.count) * 44 + 12, 330))
            }
        }
    }

    // MARK: More

    private var more: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showMore.toggle() }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("More").fontWeight(.medium)
                        Text("Screenshots, brightness, resolution, refresh rate")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(showMore ? 90 : 0))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showMore {
                if features.isEnabled(.screenshots) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Screenshot").font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            captureButton("Area", icon: "rectangle.dashed", action: .captureArea) { screenshots.capture(.area) }
                            captureButton("Window", icon: "macwindow", action: .captureWindow) { screenshots.capture(.window) }
                            captureButton("Screen", icon: "display", action: .captureFullScreen) { screenshots.capture(.fullScreen) }
                        }
                    }
                }
                if features.isEnabled(.displays), !displays.displays.isEmpty {
                    ForEach(displays.displays) { display in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(display.name).font(.caption).foregroundStyle(.secondary)
                            BrightnessSlider(display: display, compact: true, showsName: false)
                            ResolutionSlider(display: display, compact: true)
                            RefreshRateRow(display: display, compact: true)
                        }
                    }
                }
                if !features.isEnabled(.screenshots) && !features.isEnabled(.displays) {
                    Text("Turn on Screenshots or Displays in MacPilot to see them here.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func captureButton(_ title: String, icon: String, action: ShortcutAction, run: @escaping () -> Void) -> some View {
        Button {
            close()
            run()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption)
                Text(shortcuts.shortcut(for: action)?.display ?? " ")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Button("Open MacPilot") {
                close()
                AppWindows.showMain()
            }
            Spacer()
            Button("Quit MacPilot") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
