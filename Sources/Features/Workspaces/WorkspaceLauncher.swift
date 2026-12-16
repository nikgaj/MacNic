import AppKit

/// Opens one workspace: starts what's missing, then puts each window in its place as it appears.
final class WorkspaceLauncher {
    struct Result {
        /// Couldn't be started, e.g. because the app was uninstalled.
        var notOpened: [String] = []
        /// Running, but no window could be placed.
        var notPlaced: [String] = []
    }

    private final class Job {
        let app: WorkspaceApp
        let target: CGRect?
        let deadline: Date
        var pid: pid_t?
        var launched = false
        var done = false
        var placed = false
        /// Where the window ended up after we moved it. Apps can refuse a size.
        var lastFrame: CGRect?
        var settledSince = Date()
        var moves = 0

        init(app: WorkspaceApp, target: CGRect?, deadline: Date) {
            self.app = app
            self.target = target
            self.deadline = deadline
        }
    }

    private let queue = DispatchQueue(label: "MacPilot.workspaces", qos: .userInitiated)
    private let jobs: [Job]
    private let startedIn: pid_t?
    private let hidesOthers: Bool
    private let completion: (Result) -> Void
    private var result = Result()
    /// Only used on the queue.
    private var cancelled = false

    /// Slow apps such as Teams can take a while to show their window.
    private static let launchTimeout: TimeInterval = 45
    private static let runningTimeout: TimeInterval = 8
    private static let interval: TimeInterval = 0.3
    /// Freshly started apps often move their window once more; keep correcting for this long.
    private static let settleTime: TimeInterval = 2.5
    private static let maxMoves = 5

    /// Call on the main thread. `frames` is empty without the Accessibility permission.
    init(workspace: Workspace, frames: [String: CGRect], completion: @escaping (Result) -> Void) {
        self.completion = completion
        startedIn = NSWorkspace.shared.frontmostApplication?.processIdentifier
        jobs = workspace.apps.map { app in
            let running = Self.running(app.bundleID)
            let job = Job(app: app, target: frames[app.bundleID],
                          deadline: Date() + (running == nil ? Self.launchTimeout : Self.runningTimeout))
            job.pid = running?.processIdentifier
            job.launched = running == nil
            return job
        }
        hidesOthers = workspace.hideOthers
        if hidesOthers { Self.hideApps(except: workspace.apps) }
    }

    func start() {
        for job in jobs { open(job) }
        queue.asyncAfter(deadline: .now() + 0.1) { self.step() }
    }

    func cancel() {
        queue.async { self.cancelled = true }
    }

    private static func running(_ bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }
    }

    private static func hideApps(except apps: [WorkspaceApp]) {
        let keep = Set(apps.map(\.bundleID))
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app != .current && !keep.contains(app.bundleIdentifier ?? "") {
            app.hide()
        }
    }

    /// Starts the app. For a running one this is like clicking it in the Dock: it reopens a closed window.
    private func open(_ job: Job) {
        Self.running(job.app.bundleID)?.unhide()
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: job.app.bundleID) else {
            queue.async { self.fail(job) }
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, _ in
            self.queue.async {
                if let app {
                    job.pid = app.processIdentifier
                    // Nothing to place: opening it was all we had to do.
                    if job.target == nil { job.done = true }
                } else {
                    self.fail(job)
                }
            }
        }
    }

    private func fail(_ job: Job) {
        guard !job.done else { return }
        job.done = true
        result.notOpened.append(job.app.name)
    }

    // MARK: Placing (on the queue)

    private func step() {
        guard !cancelled else { return }
        for job in jobs where !job.done {
            place(job)
            if !job.done, Date() > job.deadline {
                job.done = true
                if job.pid == nil {
                    result.notOpened.append(job.app.name)
                } else if job.target != nil, !job.placed {
                    result.notPlaced.append(job.app.name)
                }
            }
        }
        if jobs.allSatisfy(\.done) {
            finish()
        } else {
            queue.asyncAfter(deadline: .now() + Self.interval) { self.step() }
        }
    }

    private func place(_ job: Job) {
        guard let target = job.target, let pid = job.pid else { return }
        let app = WindowControl.app(pid)
        guard let window = WindowControl.mainWindow(of: app) else {
            if let minimized = WindowControl.mainWindow(of: app, includeMinimized: true) {
                WindowControl.restoreFromDock(minimized)
            }
            return
        }
        if WindowControl.isFullScreen(window) {
            WindowControl.leaveFullScreen(window)
            return
        }
        guard let frame = WindowControl.frame(of: window) else { return }

        if job.lastFrame == nil || !Self.same(frame, job.lastFrame!) {
            guard job.moves < Self.maxMoves else {
                job.done = true
                return
            }
            job.moves += 1
            if !Self.same(frame, target) { WindowControl.move(window, of: app, to: target) }
            job.lastFrame = WindowControl.frame(of: window) ?? target
            job.settledSince = Date()
            job.placed = true
        } else if !job.launched || Date().timeIntervalSince(job.settledSince) >= Self.settleTime {
            job.done = true
        }
    }

    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 2 && abs(a.minY - b.minY) < 2 && abs(a.width - b.width) < 2 && abs(a.height - b.height) < 2
    }

    private func finish() {
        // Don't pull the user out of another app they switched to while waiting.
        let pids = jobs.filter(\.placed).compactMap(\.pid)
        let front = DispatchQueue.main.sync { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        if hidesOthers || front == nil || front == startedIn || front == getpid() || pids.contains(front!) {
            // The first app in the list ends up in front.
            for pid in pids.reversed() {
                let app = WindowControl.app(pid)
                if let window = WindowControl.mainWindow(of: app) { WindowControl.bringToFront(window, of: app) }
            }
        }
        let result = self.result
        DispatchQueue.main.async { self.completion(result) }
    }
}
