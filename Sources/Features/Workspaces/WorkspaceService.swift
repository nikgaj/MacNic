import AppKit

/// Stores the workspaces and opens them.
final class WorkspaceService: ObservableObject {
    /// A running app that can be added to a workspace.
    struct Candidate: Identifiable {
        let app: WorkspaceApp
        /// Nil when it isn't open right now, so its saved place is kept.
        let placement: WindowPlacement?
        var id: String { app.bundleID }
    }

    @Published private(set) var items: [Workspace] = []
    @Published private(set) var opening: UUID?
    @Published private(set) var screens: [ScreenInfo] = []

    private static let key = "workspaces.items"
    private let defaults: UserDefaults
    private let toast = Toast()
    private var launcher: WorkspaceLauncher?
    private var currentRun: UUID?
    private var running = false
    private var screenObserver: Any?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode([Workspace].self, from: data) {
            items = saved
        }
        items.forEach { ShortcutCenter.shared.load(.workspace($0.id)) }
    }

    func start() {
        guard !running else { return }
        running = true
        screens = ScreenInfo.current()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screens = ScreenInfo.current() }
        items.forEach(register)
    }

    func stop() {
        guard running else { return }
        running = false
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        launcher?.cancel()
        launcher = nil
        opening = nil
        toast.hide()
        items.forEach { ShortcutCenter.shared.setHandler(.workspace($0.id), nil) }
    }

    /// Clears the shortcuts. The workspaces themselves are the user's own work, so they stay.
    func resetToDefaults() {
        items.forEach { ShortcutCenter.shared.set(nil, for: .workspace($0.id)) }
    }

    // MARK: Editing

    func save(_ workspace: Workspace) {
        if let index = items.firstIndex(where: { $0.id == workspace.id }) {
            items[index] = workspace
        } else {
            items.append(workspace)
            if running { register(workspace) }
        }
        store()
    }

    func delete(_ workspace: Workspace) {
        items.removeAll { $0.id == workspace.id }
        ShortcutCenter.shared.remove(.workspace(workspace.id))
        store()
    }

    private func store() {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: Self.key) }
    }

    private func register(_ workspace: Workspace) {
        let id = workspace.id
        ShortcutCenter.shared.setHandler(.workspace(id)) { [weak self] in
            if let item = self?.items.first(where: { $0.id == id }) { self?.open(item) }
        }
    }

    /// Finds the apps with a window on the current desktop, and where those windows are.
    func findOpenApps(completion: @escaping ([Candidate]) -> Void) {
        let screens = ScreenInfo.current()
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != .current && !$0.isHidden && $0.bundleIdentifier != nil }
            .map { (pid: $0.processIdentifier, app: WorkspaceApp(bundleID: $0.bundleIdentifier!, name: $0.localizedName ?? $0.bundleIdentifier!)) }
        DispatchQueue.global(qos: .userInitiated).async {
            var seen = Set<String>()
            let found = apps.compactMap { entry -> Candidate? in
                guard let window = WindowControl.mainWindow(of: WindowControl.app(entry.pid)),
                      let frame = WindowControl.frame(of: window),
                      let screen = screens.max(by: { Self.overlap($0.frame, frame) < Self.overlap($1.frame, frame) }),
                      seen.insert(entry.app.bundleID).inserted else { return nil }
                return Candidate(app: entry.app, placement: WindowPlacement(screenID: screen.id, window: frame, area: screen.area))
            }
            .sorted { $0.app.name.localizedCaseInsensitiveCompare($1.app.name) == .orderedAscending }
            DispatchQueue.main.async { completion(found) }
        }
    }

    /// Saves where the workspace's windows are now, for the monitors connected now.
    func updateLayout(of workspace: Workspace) {
        let screens = ScreenInfo.current()
        findOpenApps { [weak self] found in
            guard let self, var item = self.items.first(where: { $0.id == workspace.id }) else { return }
            let open = found.filter { candidate in item.apps.contains { $0.id == candidate.id } }
            guard !open.isEmpty else {
                self.toast.show("None of \(item.name)'s apps have an open window",
                                symbol: "exclamationmark.triangle.fill", color: .systemOrange, duration: 4)
                return
            }
            // Apps that aren't open keep the place they had.
            var layout = item.savedLayout(for: screens) ?? WorkspaceLayout(screens: screens, windows: [:])
            layout.add(open, on: screens)
            item.save(layout)
            self.save(item)
            let missing = item.apps.filter { layout.windows[$0.id] == nil }.map(\.name)
            if missing.isEmpty {
                self.toast.show("\(item.name) layout saved")
            } else {
                self.toast.show("Layout saved, except \(Self.list(missing)): not open",
                                symbol: "exclamationmark.triangle.fill", color: .systemOrange, duration: 4)
            }
        }
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let r = a.intersection(b)
        return r.isNull ? 0 : r.width * r.height
    }

    // MARK: Opening

    func open(_ workspace: Workspace) {
        launcher?.cancel()
        let allowed = AXIsProcessTrusted()
        let screens = ScreenInfo.current()
        let frames = allowed ? workspace.bestLayout(for: screens)?.frames(on: screens) ?? [:] : [:]
        opening = workspace.id
        toast.show("Opening \(workspace.name)…", symbol: workspace.icon, color: .controlAccentColor)

        let run = UUID()
        currentRun = run
        let launcher = WorkspaceLauncher(workspace: workspace, frames: frames) { [weak self] result in
            // Another workspace may have been opened in the meantime.
            guard let self, self.launcher != nil, self.currentRun == run else { return }
            self.launcher = nil
            self.opening = nil
            self.report(result, for: workspace, allowed: allowed)
        }
        self.launcher = launcher
        launcher.start()
    }

    private func report(_ result: WorkspaceLauncher.Result, for workspace: Workspace, allowed: Bool) {
        var problems: [String] = []
        if !result.notOpened.isEmpty { problems.append("couldn't open \(Self.list(result.notOpened))") }
        if !result.notPlaced.isEmpty { problems.append("no window found for \(Self.list(result.notPlaced))") }
        if !allowed { problems.append("allow Accessibility to place windows") }
        if problems.isEmpty {
            toast.show("\(workspace.name) is ready")
        } else {
            toast.show("\(workspace.name): " + problems.joined(separator: ", "),
                       symbol: "exclamationmark.triangle.fill", color: .systemOrange, duration: 5)
        }
    }

    private static func list(_ names: [String]) -> String {
        names.count > 2 ? "\(names.count) apps" : names.joined(separator: " and ")
    }
}

extension WorkspaceLayout {
    /// Adds window places measured on the given screens, which are the same setup as this layout's.
    mutating func add(_ apps: [WorkspaceService.Candidate], on current: [ScreenInfo]) {
        // Monitor IDs can change between visits, so move the older places to the new IDs first.
        adopt(current)
        for app in apps { if let placement = app.placement { windows[app.id] = placement } }
    }
}
