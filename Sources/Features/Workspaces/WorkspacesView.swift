import SwiftUI

struct WorkspacesView: View {
    @EnvironmentObject private var service: WorkspaceService
    @State private var hasAccessibility = ClipboardService.hasAccessibility
    @State private var editing: Workspace?
    @State private var deleting: Workspace?

    var body: some View {
        Form {
            if !hasAccessibility {
                Section {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading) {
                            Text("Accessibility permission needed").fontWeight(.semibold)
                            Text("Without it, MacPilot can open your apps but can't see or place their windows.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Grant…") { ClipboardService.requestAccessibility() }
                    }
                }
            }
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Arrange your windows first, then save them as a workspace.")
                        Text("Opening it later starts what's missing and puts every window back in its place.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("New Workspace…") { editing = Workspace(name: "") }
                        .buttonStyle(.borderedProminent)
                        .disabled(!hasAccessibility)
                }
            }
            ForEach(service.items) { workspace in
                WorkspaceSection(workspace: workspace, hasAccessibility: hasAccessibility,
                                 edit: { editing = workspace }, delete: { deleting = workspace })
            }
            if !service.items.isEmpty {
                Section {} footer: {
                    Text("Each app's main window is placed, on the desktop you're on. Some apps have a minimum size and may not fit a small spot.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Feature.workspaces.title)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasAccessibility = ClipboardService.hasAccessibility
        }
        .sheet(item: $editing) { WorkspaceEditor(workspace: $0).environmentObject(service) }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { workspace in
            Button("Delete Workspace", role: .destructive) { service.delete(workspace) }
        } message: { _ in
            Text("Your apps and windows aren't affected.")
        }
    }
}

private struct WorkspaceSection: View {
    let workspace: Workspace
    let hasAccessibility: Bool
    let edit: () -> Void
    let delete: () -> Void
    @EnvironmentObject private var service: WorkspaceService

    var body: some View {
        let saved = workspace.savedLayout(for: service.screens)
        Section {
            HStack(spacing: 10) {
                Image(systemName: workspace.icon).font(.title3).foregroundStyle(Color.accentColor).frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(workspace.name).font(.headline)
                    Text(workspace.apps.map(\.name).joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if service.opening == workspace.id { ProgressView().controlSize(.small) }
                Button("Open") { service.open(workspace) }.buttonStyle(.borderedProminent)
                Menu {
                    Button("Edit…", action: edit)
                    Divider()
                    Button("Delete…", role: .destructive, action: delete)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Edit or delete")
            }
            HStack(alignment: .center, spacing: Spacing.medium) {
                if let layout = workspace.bestLayout(for: service.screens) {
                    LayoutPreview(layout: layout, apps: workspace.apps)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(saved == nil ? "No layout for these monitors yet" : "Layout saved for these monitors")
                        .fontWeight(.medium)
                    Text(saved == nil
                         ? "Until you save one, the closest layout is scaled to fit. Arrange your windows, then click Update Layout."
                         : "Moved things around? Click Update Layout to save the new positions.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Update Layout") { service.updateLayout(of: workspace) }
                        .disabled(!hasAccessibility)
                        .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            ShortcutRecorder(action: .workspace(workspace.id))
        }
    }
}

/// A small drawing of the screens with each app's icon where its window goes.
struct LayoutPreview: View {
    let layout: WorkspaceLayout
    let apps: [WorkspaceApp]

    var body: some View {
        let bounds = layout.screens.reduce(CGRect.null) { $0.union($1.frame) }
        let scale = bounds.isNull ? 0 : min(210 / bounds.width, 100 / bounds.height)
        ZStack(alignment: .topLeading) {
            ForEach(layout.screens, id: \.id) { screen in
                box(screen.frame, in: bounds, scale: scale) {
                    RoundedRectangle(cornerRadius: 4).fill(.quaternary)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary.opacity(0.5)))
                }
            }
            // The first app is in front.
            ForEach(apps.reversed()) { app in
                if let placement = layout.windows[app.bundleID],
                   let screen = layout.screens.first(where: { $0.id == placement.screenID }) {
                    box(placement.rect(in: screen.area), in: bounds, scale: scale) {
                        RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.25))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.accentColor.opacity(0.7)))
                            .overlay(AppIcon(bundleID: app.bundleID, size: 18))
                            .padding(1)
                    }
                    .help(app.name)
                }
            }
        }
        .frame(width: bounds.isNull ? 0 : bounds.width * scale, height: bounds.isNull ? 0 : bounds.height * scale, alignment: .topLeading)
    }

    private func box<V: View>(_ rect: CGRect, in bounds: CGRect, scale: CGFloat, @ViewBuilder content: () -> V) -> some View {
        content()
            .frame(width: max(rect.width * scale, 4), height: max(rect.height * scale, 4))
            .offset(x: (rect.minX - bounds.minX) * scale, y: (rect.minY - bounds.minY) * scale)
    }
}

struct AppIcon: View {
    let bundleID: String
    let size: CGFloat

    var body: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: "questionmark.app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Editor

/// Creates a workspace from the open windows, or changes an existing one.
private struct WorkspaceEditor: View {
    @State var workspace: Workspace
    @EnvironmentObject private var service: WorkspaceService
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [WorkspaceService.Candidate]?
    @State private var selected = Set<String>()

    private var isNew: Bool { !service.items.contains { $0.id == workspace.id } }
    private var name: String { workspace.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(isNew ? "New workspace" : "Edit workspace") {
                    TextField("Name", text: $workspace.name, prompt: Text("Work"))
                    LabeledContent("Icon") {
                        HStack(spacing: 4) {
                            ForEach(Workspace.icons, id: \.self) { icon in
                                Button { workspace.icon = icon } label: {
                                    Image(systemName: icon)
                                        .frame(width: 26, height: 24)
                                        .foregroundStyle(workspace.icon == icon ? Color.white : .secondary)
                                        .background(workspace.icon == icon ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 5))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Section {
                    if let candidates {
                        if candidates.isEmpty {
                            Text("No open windows found. Open the apps you want, then try again.").foregroundStyle(.secondary)
                        }
                        ForEach(candidates) { candidate in
                            Toggle(isOn: binding(for: candidate.id)) {
                                HStack {
                                    AppIcon(bundleID: candidate.id, size: 20)
                                    Text(candidate.app.name)
                                    if candidate.placement == nil {
                                        Text("Not open").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                } header: {
                    HStack {
                        Text("Apps")
                        Spacer()
                        Button("Look Again", action: load).buttonStyle(.link).font(.callout)
                    }
                } footer: {
                    Text(isNew ? "Windows are saved where they are right now. Minimized and full-screen apps on other desktops aren't listed."
                               : "Apps you already had keep their place. Use Update Layout to save new positions.")
                }
                Section {
                    Toggle("Hide all other apps when opening", isOn: $workspace.hideOthers)
                }
                if !isNew, !workspace.layouts.isEmpty {
                    Section("Saved monitor setups") {
                        ForEach(Array(workspace.layouts.enumerated()), id: \.offset) { index, layout in
                            HStack {
                                Text(layout.title)
                                if layout.isFor(service.screens) {
                                    Text("Connected now").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button { workspace.layouts.remove(at: index) } label: { Image(systemName: "trash") }
                                    .buttonStyle(.borderless)
                                    .help("Remove this layout")
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.isEmpty || selected.isEmpty || candidates == nil)
            }
            .padding(12)
        }
        .frame(width: 500, height: 560)
        .onAppear {
            selected = Set(workspace.apps.map(\.bundleID))
            load()
        }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(get: { selected.contains(id) },
                set: { if $0 { selected.insert(id) } else { selected.remove(id) } })
    }

    private func load() {
        service.findOpenApps { found in
            let missing = workspace.apps.filter { app in !found.contains { $0.id == app.id } }
            candidates = found + missing.map { .init(app: $0, placement: nil) }
        }
    }

    private func save() {
        var result = workspace
        result.name = name
        let added = (candidates ?? []).filter { candidate in
            selected.contains(candidate.id) && !workspace.apps.contains { $0.id == candidate.id }
        }
        result.apps = workspace.apps.filter { selected.contains($0.id) } + added.map(\.app)
        for index in result.layouts.indices {
            result.layouts[index].windows = result.layouts[index].windows.filter { selected.contains($0.key) }
        }
        let screens = ScreenInfo.current()
        // Without a layout for these monitors, an existing workspace waits for Update Layout.
        if var layout = result.savedLayout(for: screens) ?? (isNew ? WorkspaceLayout(screens: screens, windows: [:]) : nil) {
            layout.add(added, on: screens)
            result.save(layout)
        }
        service.save(result)
        dismiss()
    }
}

// MARK: - Menu bar panel

/// One button per workspace, in the menu bar panel.
struct WorkspacePanelSection: View {
    let close: () -> Void
    @ObservedObject private var service = AppModel.shared.workspaces
    @ObservedObject private var shortcuts = ShortcutCenter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Workspaces").font(.caption).foregroundStyle(.secondary)
            if service.items.isEmpty {
                Button("Create a workspace…") {
                    close()
                    AppWindows.showMain(page: .feature(.workspaces))
                }
                .buttonStyle(.link)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(service.items) { workspace in
                        Button {
                            close()
                            service.open(workspace)
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: workspace.icon).font(.title3)
                                Text(workspace.name).font(.caption).lineLimit(1)
                                if let shortcut = shortcuts.shortcut(for: .workspace(workspace.id)) {
                                    Text(shortcut.display).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                        .help("Open \(workspace.apps.map(\.name).joined(separator: ", "))")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
