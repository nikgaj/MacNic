import SwiftUI

/// The panel that opens from the clipboard icon in the menu bar: recent history, nothing else.
struct ClipboardMenuPanel: View {
    let close: () -> Void

    @EnvironmentObject private var clipboard: ClipboardService
    @ObservedObject private var shortcuts = ShortcutCenter.shared
    @State private var hovered: UUID?

    private let maxItems = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            history
            Divider()
            HStack {
                Button("Clipboard Settings…") {
                    close()
                    AppWindows.showMain(page: .feature(.clipboard))
                }
                Spacer()
            }
            .buttonStyle(.borderless)
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 340)
    }

    private var header: some View {
        HStack {
            Label("Clipboard", systemImage: "doc.on.clipboard").font(.headline)
            Spacer()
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
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var history: some View {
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
