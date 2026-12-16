import AppKit
import Darwin

struct ProcessUsage: Identifiable, Equatable {
    let id: pid_t
    let name: String
    /// Share of the whole CPU (all cores), 0...100 — same scale as the menu bar.
    var cpu: Double
    /// Physical footprint in bytes, like Activity Monitor's Memory column.
    var memory: UInt64
    let isApp: Bool

    var pid: pid_t { id }
}

/// Samples per-process CPU and memory for the current user's processes.
/// Runs only while someone is looking (a stats panel is open).
final class ProcessMonitor: ObservableObject {
    static let shared = ProcessMonitor()

    @Published private(set) var processes: [ProcessUsage] = []

    private var timer: Timer?
    private var viewers = 0
    // Sampling state; touched only on `queue`.
    private var lastCPUTime: [pid_t: UInt64] = [:]
    private var lastSample: UInt64 = 0
    private var names: [pid_t: (name: String, isApp: Bool)] = [:]
    private let queue = DispatchQueue(label: "MacPilot.processes", qos: .utility)

    private static let coreCount = max(1, ProcessInfo.processInfo.activeProcessorCount)

    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(info.denom))
    }()

    // MARK: Viewers

    func beginViewing() {
        viewers += 1
        guard timer == nil else { return }
        sample()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.sample() }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func endViewing() {
        viewers = max(0, viewers - 1)
        guard viewers == 0 else { return }
        timer?.invalidate()
        timer = nil
        processes = []
        // A sample may still be running, so clear its state on the same queue.
        queue.async { [weak self] in
            self?.lastCPUTime.removeAll()
            self?.names.removeAll()
            self?.lastSample = 0
        }
    }

    func top(by keyPath: KeyPath<ProcessUsage, Double>, limit: Int = 8) -> [ProcessUsage] {
        Array(processes.sorted { $0[keyPath: keyPath] > $1[keyPath: keyPath] }.prefix(limit))
    }

    func topByMemory(limit: Int = 8) -> [ProcessUsage] {
        Array(processes.sorted { $0.memory > $1.memory }.prefix(limit))
    }

    // MARK: Actions

    /// Asks the process to quit (like Quit in the Dock).
    func quit(_ process: ProcessUsage) {
        if let app = NSRunningApplication(processIdentifier: process.pid) {
            app.terminate()
        } else {
            kill(process.pid, SIGTERM)
        }
    }

    /// Ends the process immediately; unsaved work is lost.
    func forceQuit(_ process: ProcessUsage) {
        if let app = NSRunningApplication(processIdentifier: process.pid) {
            app.forceTerminate()
        } else {
            kill(process.pid, SIGKILL)
        }
    }

    static func icon(for pid: pid_t) -> NSImage? {
        NSRunningApplication(processIdentifier: pid)?.icon
    }

    // MARK: Sampling

    private func sample() {
        // Resolve app names on the main thread (NSRunningApplication), then sample off the main thread.
        let apps = Dictionary(NSWorkspace.shared.runningApplications.compactMap { app -> (pid_t, String)? in
            guard let name = app.localizedName else { return nil }
            return (app.processIdentifier, name)
        }, uniquingKeysWith: { first, _ in first })

        queue.async { [weak self] in
            guard let self else { return }
            let result = self.collect(apps: apps)
            DispatchQueue.main.async {
                if self.timer != nil { self.processes = result }
            }
        }
    }

    private func collect(apps: [pid_t: String]) -> [ProcessUsage] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard filled > 0 else { return [] }

        let now = mach_absolute_time()
        let elapsed = lastSample == 0 ? 0 : Self.nanoseconds(now - lastSample)
        lastSample = now
        let me = getuid()
        let ownPID = getpid()

        var seen: [pid_t: UInt64] = [:]
        var result: [ProcessUsage] = []
        for pid in pids.prefix(Int(filled)) where pid > 0 && pid != ownPID {
            var info = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) == 0
                }
            }
            // Other users' processes (root, system daemons) can't be read or quit; skip them.
            guard ok, Self.owner(of: pid) == me else { continue }

            let cpuTime = Self.nanoseconds(info.ri_user_time + info.ri_system_time)
            seen[pid] = cpuTime
            var cpu = 0.0
            if elapsed > 0, let previous = lastCPUTime[pid], cpuTime >= previous {
                // Divide by the core count so it matches the menu bar's whole-CPU percentage.
                cpu = Double(cpuTime - previous) / Double(elapsed) * 100 / Double(Self.coreCount)
            }

            let label: (name: String, isApp: Bool)
            if let name = apps[pid] {
                label = (name, true)
            } else if let cached = names[pid] {
                label = cached
            } else {
                label = (Self.processName(pid), false)
            }
            names[pid] = label

            result.append(ProcessUsage(id: pid, name: label.name, cpu: cpu, memory: info.ri_phys_footprint, isApp: label.isApp))
        }
        lastCPUTime = seen
        names = names.filter { seen[$0.key] != nil }
        return result
    }

    private static func nanoseconds(_ machTime: UInt64) -> UInt64 {
        machTime / timebase.denom * timebase.numer + (machTime % timebase.denom) * timebase.numer / timebase.denom
    }

    private static func owner(of pid: pid_t) -> uid_t? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
        return info.pbsi_uid
    }

    private static func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        if proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 {
            let path = String(cString: buffer)
            // Show "Safari" for ".../Safari.app/Contents/MacOS/Safari"-style paths, else the binary name.
            return (path as NSString).lastPathComponent
        }
        var name = [CChar](repeating: 0, count: 64)
        proc_name(pid, &name, UInt32(name.count))
        let short = String(cString: name)
        return short.isEmpty ? "Process \(pid)" : short
    }
}
