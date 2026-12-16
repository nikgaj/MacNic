import SwiftUI

struct ClipboardView: View {
    @EnvironmentObject private var service: ClipboardService
    @AppStorage(ClipboardPrefs.maxItems) private var maxItems = 200
    @AppStorage(ClipboardPrefs.autoPaste) private var autoPaste = true
    @AppStorage(ClipboardPrefs.showInMenuBar) private var showInMenuBar = true
    @AppStorage(ClipboardPrefs.showToast) private var showToast = false

    @State private var query = ""
    @State private var hasAccessibility = ClipboardService.hasAccessibility
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 0) {
            settings
            Divider()
            history
        }
        .navigationTitle("Clipboard")
        .searchable(text: $query, placement: .toolbar, prompt: "Search history")
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasAccessibility = ClipboardService.hasAccessibility
        }
        .confirmationDialog("Clear clipboard history?", isPresented: $confirmClear) {
            Button("Clear (keep pinned)", role: .destructive) { service.clear(keepPinned: true) }
            Button("Clear everything", role: .destructive) { service.clear(keepPinned: false) }
        }
    }

    private var settings: some View {
        Form {
            Section {
                Toggle("Show clipboard icon in the menu bar", isOn: $showInMenuBar)
                ShortcutRecorder(action: .clipboardPanel)
                Picker("Keep", selection: $maxItems) {
                    ForEach([50, 100, 200, 500, 1000], id: \.self) { Text("\($0) items").tag($0) }
                }
                Toggle("Paste into the current app when choosing an item", isOn: $autoPaste)
                Toggle("Show a message when something is copied", isOn: $showToast)
                if autoPaste && !hasAccessibility {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("Needs Accessibility permission. Until then, items are only copied.")
                            .font(.caption)
                        Spacer()
                        Button("Grant…") { ClipboardService.requestAccessibility() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: autoPaste && !hasAccessibility ? 310 : 270)
    }

    private var history: some View {
        let results = ClipboardPanelView.filter(service.items, query: query)
        return Group {
            if results.isEmpty {
                Text(service.items.isEmpty ? "Copy something and it will show up here." : "No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(results) { item in
                    ClipRow(item: item, image: service.thumbnail(for: item))
                        .contextMenu { menu(for: item) }
                        .onTapGesture(count: 2) { service.copy(item) }
                }
            }
        }
        .toolbar {
            ToolbarItem {
                Button { service.showPanel() } label: { Label("Open Panel", systemImage: "rectangle.and.text.magnifyingglass") }
                    .help("Open the history panel")
            }
            ToolbarItem {
                Button { confirmClear = true } label: { Label("Clear", systemImage: "trash") }
                    .help("Clear history")
                    .disabled(service.items.isEmpty)
            }
        }
    }

    @ViewBuilder
    private func menu(for item: ClipItem) -> some View {
        Button("Copy") { service.copy(item) }
        Button(item.pinned ? "Unpin" : "Pin") { service.togglePin(item) }
        Divider()
        Button("Delete", role: .destructive) { service.delete(item) }
    }
}
