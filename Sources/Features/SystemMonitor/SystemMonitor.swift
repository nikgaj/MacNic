import Foundation
import Darwin
import IOKit.ps

struct BatteryInfo: Equatable {
    /// 0...1
    var level: Double
    var isCharging: Bool
    var onAC: Bool
    var minutesRemaining: Int?
}

struct MemoryBreakdown: Equatable {
    var app: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var cached: UInt64 = 0
    var swapUsed: UInt64 = 0
}

struct SystemSnapshot {
    /// 0...1
    var cpuUsage: Double = 0
    var cpuUser: Double = 0
    var cpuSystem: Double = 0
    var memory = MemoryBreakdown()
    var memoryUsed: UInt64 = 0
    var memoryTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    /// Bytes per second.
    var networkIn: Double = 0
    var networkOut: Double = 0
    var diskUsed: Int64 = 0
    var diskTotal: Int64 = 0
    var battery: BatteryInfo?
    /// 0...1, nil if unavailable.
    var gpuUsage: Double?

    var memoryUsage: Double {
        memoryTotal == 0 ? 0 : Double(memoryUsed) / Double(memoryTotal)
    }

    var diskUsage: Double {
        diskTotal == 0 ? 0 : Double(diskUsed) / Double(diskTotal)
    }
}

/// Samples system statistics on a timer while running.
final class SystemMonitor: ObservableObject {
    static let historyLength = 60

    @Published private(set) var snapshot = SystemSnapshot()
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memoryHistory: [Double] = []
    @Published private(set) var gpuHistory: [Double] = []
    @Published private(set) var isRunning = false

    private var timer: Timer?
    private var lastCPUTicks: (user: UInt64, system: UInt64, total: UInt64)?
    private var lastNetwork: (inBytes: UInt64, outBytes: UInt64, time: Date)?
    private var tick = 0
    private var interval: TimeInterval = 2
    private let diskQueue = DispatchQueue(label: "MacPilot.disk", qos: .utility)

    func start() {
        guard timer == nil else { return }
        isRunning = true
        sample()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.sample() }
        timer.tolerance = interval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Changes how often stats refresh; restarts the timer if running.
    func setInterval(_ seconds: TimeInterval) {
        let seconds = max(0.5, seconds)
        guard seconds != interval else { return }
        interval = seconds
        if timer != nil {
            timer?.invalidate()
            timer = nil
            let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.sample() }
            timer.tolerance = interval * 0.1
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        lastCPUTicks = nil
        lastNetwork = nil
    }

    private func sample() {
        var next = snapshot
        if let cpu = Self.readCPUUsage(previous: &lastCPUTicks) {
            next.cpuUsage = cpu.user + cpu.system
            next.cpuUser = cpu.user
            next.cpuSystem = cpu.system
        }
        if let memory = Self.readMemory() {
            next.memory = memory
            next.memoryUsed = memory.app + memory.wired + memory.compressed
        }
        if let net = readNetworkRates() {
            next.networkIn = net.inRate
            next.networkOut = net.outRate
        }
        // Disk changes slowly; refresh about every 30 s.
        if tick % max(1, Int(30 / interval)) == 0 { refreshDisk() }
        next.battery = Self.readBattery()
        next.gpuUsage = Self.readGPU()
        tick += 1

        snapshot = next
        append(next.cpuUsage, to: &cpuHistory)
        append(next.memoryUsage, to: &memoryHistory)
        if let gpu = next.gpuUsage { append(gpu, to: &gpuHistory) }
    }

    /// Reading free space can take tens of milliseconds, so it stays off the main thread.
    private func refreshDisk() {
        diskQueue.async { [weak self] in
            guard let disk = Self.readDisk() else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                var next = self.snapshot
                next.diskUsed = disk.used
                next.diskTotal = disk.total
                self.snapshot = next
            }
        }
    }

    private func append(_ value: Double, to history: inout [Double]) {
        history.append(value)
        if history.count > Self.historyLength {
            history.removeFirst(history.count - Self.historyLength)
        }
    }

    // MARK: - CPU

    private static func readCPUUsage(previous: inout (user: UInt64, system: UInt64, total: UInt64)?) -> (user: Double, system: Double)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let user = UInt64(info.cpu_ticks.0) + UInt64(info.cpu_ticks.3) // user + nice
        let system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2)
        let total = user + system + idle

        defer { previous = (user, system, total) }
        guard let prev = previous, total > prev.total else { return nil }
        let dt = Double(total - prev.total)
        return (Double(user &- prev.user) / dt, Double(system &- prev.system) / dt)
    }

    // MARK: - Memory

    /// Matches Activity Monitor: used = app memory + wired + compressed.
    private static func readMemory() -> MemoryBreakdown? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let page = UInt64(vm_kernel_page_size)
        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0)

        return MemoryBreakdown(
            app: (UInt64(stats.internal_page_count) &- UInt64(stats.purgeable_count)) * page,
            wired: UInt64(stats.wire_count) * page,
            compressed: UInt64(stats.compressor_page_count) * page,
            cached: (UInt64(stats.external_page_count) + UInt64(stats.purgeable_count)) * page,
            swapUsed: swap.xsu_used
        )
    }

    // MARK: - Network

    private func readNetworkRates() -> (inRate: Double, outRate: Double)? {
        guard let totals = Self.readNetworkTotals() else { return nil }
        let now = Date()
        defer { lastNetwork = (totals.inBytes, totals.outBytes, now) }
        guard let last = lastNetwork else { return nil }
        let dt = now.timeIntervalSince(last.time)
        guard dt > 0 else { return nil }
        // Interface counters are 32-bit and can wrap; treat a decrease as zero.
        let dIn = totals.inBytes >= last.inBytes ? totals.inBytes - last.inBytes : 0
        let dOut = totals.outBytes >= last.outBytes ? totals.outBytes - last.outBytes : 0
        return (Double(dIn) / dt, Double(dOut) / dt)
    }

    private static func readNetworkTotals() -> (inBytes: UInt64, outBytes: UInt64)? {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return nil }
        defer { freeifaddrs(addrs) }

        var inBytes: UInt64 = 0
        var outBytes: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = cursor {
            defer { cursor = ifa.pointee.ifa_next }
            let flags = Int32(ifa.pointee.ifa_flags)
            guard let addr = ifa.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_LINK),
                  flags & IFF_UP != 0,
                  flags & IFF_LOOPBACK == 0,
                  let data = ifa.pointee.ifa_data else { continue }
            let ifData = data.assumingMemoryBound(to: if_data.self).pointee
            inBytes += UInt64(ifData.ifi_ibytes)
            outBytes += UInt64(ifData.ifi_obytes)
        }
        return (inBytes, outBytes)
    }

    // MARK: - GPU

    private static func readGPU() -> Double? {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let stats = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
                  let utilization = stats["Device Utilization %"] as? Int else { continue }
            best = max(best ?? 0, min(1, Double(utilization) / 100))
        }
        return best
    }

    // MARK: - Battery

    private static func readBattery() -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let max = info[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = info[kIOPSIsChargingKey] as? Bool ?? false
            let minutes = info[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return BatteryInfo(
                level: min(1, Double(current) / Double(max)),
                isCharging: charging,
                onAC: info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                minutesRemaining: (minutes ?? 0) > 0 ? minutes : nil
            )
        }
        return nil
    }

    // MARK: - Disk

    private static func readDisk() -> (used: Int64, total: Int64)? {
        let url = URL(fileURLWithPath: "/")
        guard let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]),
            let total = values.volumeTotalCapacity,
            let available = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return (Int64(total) - available, Int64(total))
    }
}

// MARK: - Formatting

enum StatFormat {
    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    static func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
    }

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    /// Compact rate like "1.2M" for the menu bar.
    static func compactRate(_ bytesPerSecond: Double) -> String {
        let units = ["B", "K", "M", "G"]
        var value = bytesPerSecond
        var unit = 0
        while value >= 1000 && unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        return value < 10 && unit > 0
            ? String(format: "%.1f%@", value, units[unit])
            : String(format: "%.0f%@", value, units[unit])
    }

    /// Compact bits per second like "12M" (megabits).
    static func compactBitRate(_ bytesPerSecond: Double) -> String {
        let units = ["b", "K", "M", "G"]
        var value = bytesPerSecond * 8
        var unit = 0
        while value >= 1000 && unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        return value < 10 && unit > 0
            ? String(format: "%.1f%@", value, units[unit])
            : String(format: "%.0f%@", value, units[unit])
    }

    /// "1:42" style hours and minutes.
    static func duration(minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
    }

    /// "8.1G" style gigabytes for the menu bar.
    static func compactGB(_ bytes: UInt64) -> String {
        String(format: "%.1fG", Double(bytes) / 1_073_741_824)
    }
}
