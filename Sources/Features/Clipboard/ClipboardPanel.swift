import AppKit
import Carbon
import SwiftUI

/// Selection and search state shared between the panel's keyboard handling and its view.
final class ClipboardPanelModel: ObservableObject {
    @Published var query = ""
    @Published var selectedIndex = 0
}

/// A panel that floats over the current app without activating MacPilot,
/// so pasting goes straight back to the app the user was in.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class ClipboardPanel: NSObject, NSWindowDelegate {
    private unowned let service: ClipboardService
    private let model = ClipboardPanelModel()
    private var panel: NSPanel?
    private var keyMonitor: Any?

    init(service: ClipboardService) {
        self.service = service
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() {
        isVisible ? close() : show()
    }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        model.query = ""
        model.selectedIndex = 0

        // Center on the screen with the mouse pointer.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2 + frame.height * 0.1))
        }
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func close() {
        removeKeyMonitor()
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func makePanel() -> NSPanel {
        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 440),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: ClipboardPanelView(model: model, service: service) { [weak self] item in
            self?.choose(item)
        })
        return panel
    }

    private func choose(_ item: ClipItem) {
        close()
        service.paste(item)
    }

    // MARK: Keyboard

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            let results = ClipboardPanelView.filter(self.service.items, query: self.model.query)
            switch Int(event.keyCode) {
            case kVK_DownArrow:
                self.model.selectedIndex = min(self.model.selectedIndex + 1, max(results.count - 1, 0))
                return nil
            case kVK_UpArrow:
                self.model.selectedIndex = max(self.model.selectedIndex - 1, 0)
                return nil
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if results.indices.contains(self.model.selectedIndex) {
                    self.choose(results[self.model.selectedIndex])
                }
                return nil
            case kVK_Escape:
                self.close()
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}

// MARK: - View

struct ClipboardPanelView: View {
    @ObservedObject var model: ClipboardPanelModel
    @ObservedObject var service: ClipboardService
    let choose: (ClipItem) -> Void
    @FocusState private var searchFocused: Bool

    static func filter(_ items: [ClipItem], query: String) -> [ClipItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let matched = q.isEmpty ? items : items.filter { $0.title.localizedCaseInsensitiveContains(q) || ($0.text?.localizedCaseInsensitiveContains(q) ?? false) }
        // Pinned first, then most recent.
        return matched.filter(\.pinned) + matched.filter { !$0.pinned }
    }

    var body: some View {
        let results = Self.filter(service.items, query: model.query)
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search clipboard history", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searchFocused)
                    .onChange(of: model.query) { _ in model.selectedIndex = 0 }
            }
            .padding(Spacing.medium)
            .padding(.top, 8)

            Divider()

            if results.isEmpty {
                Text(service.items.isEmpty ? "Nothing copied yet" : "No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                                ClipRow(item: item, image: service.thumbnail(for: item), selected: index == model.selectedIndex)
                                    .id(item.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { choose(item) }
                                    .onHover { if $0 { model.selectedIndex = index } }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: model.selectedIndex) { index in
                        if results.indices.contains(index) { proxy.scrollTo(results[index].id) }
                    }
                }
            }

            Divider()
            HStack {
                Text("↑↓ select   ↩ paste   esc close").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(results.count) items").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, 6)
        }
        .frame(width: 520, height: 440)
        .background(.regularMaterial)
        .onAppear { searchFocused = true }
    }
}

struct ClipRow: View {
    let item: ClipItem
    let image: NSImage?
    var selected = false

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if item.kind == .image, let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: item.kind == .files ? "doc" : "text.alignleft")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 4))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                HStack(spacing: 4) {
                    if let app = item.sourceApp { Text(app) }
                    Text(item.date, style: .relative)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if item.pinned {
                Image(systemName: "pin.fill").font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(selected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }
}
