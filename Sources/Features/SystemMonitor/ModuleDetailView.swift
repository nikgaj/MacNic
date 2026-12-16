import SwiftUI
import IOKit

/// The panel that opens when a single stat is clicked in the menu bar.
struct ModuleDetailView: View {
    let module: MenuBarModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModuleDetailHeader(module: module)
            ModuleDetailContent(module: module)
            Divider()
            DetailFooter()
        }
        .padding(14)
        .frame(width: 340)
    }
}

/// Title and current value of a module.
struct ModuleDetailHeader: View {
    let module: MenuBarModule
    @EnvironmentObject private var monitor: SystemMonitor

    var body: some View {
        HStack {
            Label(module.title, systemImage: module.systemImage).font(.headline)
            Spacer()
            Text(headline).font(.title3.monospacedDigit()).fontWeight(.semibold)
                .foregroundStyle(module == .network ? MenuBarColors.download : .primary)
        }
    }

    private var headline: String {
        let s = monitor.snapshot
        switch module {
        case .cpu: return StatFormat.percent(s.cpuUsage)
        case .gpu: return s.gpuUsage.map(StatFormat.percent) ?? "–"
        case .memory: return StatFormat.percent(s.memoryUsage)
        case .disk: return StatFormat.percent(s.diskUsage)
        case .network: return "↓ " + StatFormat.rate(s.networkIn)
        case .battery: return s.battery.map { StatFormat.percent($0.level) } ?? "–"
        }
    }
}

/// The details of one module: graphs, numbers and, for CPU and memory, the top processes.
/// Used in the menu bar panels and on the Stats page.
struct ModuleDetailContent: View {
    let module: MenuBarModule
    @EnvironmentObject private var monitor: SystemMonitor
    @ObservedObject private var processes = ProcessMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            rows
        }
        .onAppear { if module.showsProcesses { processes.beginViewing() } }
        .onDisappear { if module.showsProcesses { processes.endViewing() } }
    }

    @ViewBuilder
    private var rows: some View {
        let s = monitor.snapshot
        switch module {
        case .cpu:
            HistoryChart(values: monitor.cpuHistory, tint: .blue)
            DetailRow("User", StatFormat.percent(s.cpuUser))
            DetailRow("System", StatFormat.percent(s.cpuSystem))
            DetailRow("Idle", StatFormat.percent(max(0, 1 - s.cpuUsage)))
            ProcessList(title: "Using the most CPU",
                        footnote: "Share of the whole CPU (all \(ProcessInfo.processInfo.activeProcessorCount) cores), same scale as the total above.",
                        items: processes.top(by: \.cpu),
                        value: { String(format: "%.1f%%", $0.cpu) })

        case .memory:
            HistoryChart(values: monitor.memoryHistory, tint: .purple)
            DetailRow("Used", "\(StatFormat.bytes(s.memoryUsed)) of \(StatFormat.bytes(s.memoryTotal))")
            DetailRow("App memory", StatFormat.bytes(s.memory.app))
            DetailRow("Wired", StatFormat.bytes(s.memory.wired))
            DetailRow("Compressed", StatFormat.bytes(s.memory.compressed))
            DetailRow("Cached files", StatFormat.bytes(s.memory.cached))
            DetailRow("Swap used", StatFormat.bytes(s.memory.swapUsed))
            ProcessList(title: "Using the most memory",
                        footnote: nil,
                        items: processes.topByMemory(),
                        value: { StatFormat.bytes($0.memory) })

        case .gpu:
            HistoryChart(values: monitor.gpuHistory, tint: .orange)
            DetailRow("Utilization", s.gpuUsage.map(StatFormat.percent) ?? "Unavailable")

        case .network:
            DetailRow("Download", StatFormat.rate(s.networkIn), color: MenuBarColors.download)
            DetailRow("Upload", StatFormat.rate(s.networkOut), color: MenuBarColors.upload)

        case .disk:
            ProgressView(value: s.diskUsage)
            DetailRow("Used", StatFormat.bytes(s.diskUsed))
            DetailRow("Free", StatFormat.bytes(max(0, s.diskTotal - s.diskUsed)))
            DetailRow("Total", StatFormat.bytes(s.diskTotal))
            Button("Open Storage Settings…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") {
                    NSWorkspace.shared.open(url)
                }
            }
            .controlSize(.small)

        case .battery:
            if let battery = s.battery {
                ProgressView(value: battery.level).tint(battery.level < 0.2 ? .red : .green)
                let limit = ChargeLimitMonitor.shared.limit
                DetailRow("Status", battery.isCharging ? "Charging"
                          : ChargeLimit.isHolding(battery, limit: limit) ? "Holding at \(limit ?? 100)%"
                          : battery.onAC ? "On power adapter" : "On battery")
                DetailRow("Charge limit", limit.map { "\($0)%" } ?? "None (100%)")
                if let minutes = battery.minutesRemaining {
                    DetailRow(battery.isCharging ? "Until full" : "Time left", StatFormat.duration(minutes: minutes))
                }
                FullChargeControl(compact: true)
                BatteryHealthDisclosure()
                Divider()
                LowPowerModeRow()
            } else {
                Text("No battery").foregroundStyle(.secondary)
            }
        }
    }
}

private extension MenuBarModule {
    var showsProcesses: Bool { self == .cpu || self == .memory }
}

// MARK: - Pieces

struct DetailRow: View {
    let label: String
    let value: String
    let color: Color

    init(_ label: String, _ value: String, color: Color = .primary) {
        self.color = color
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(color)
        }
        .font(.callout)
    }
}

private struct ProcessList: View {
    let title: String
    let footnote: String?
    let items: [ProcessUsage]
    let value: (ProcessUsage) -> String

    @State private var confirmForceQuit: ProcessUsage?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.caption2).fontWeight(.semibold).foregroundStyle(.secondary)
                .padding(.top, 4)
            if items.isEmpty {
                Text("Measuring…").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(items) { process in
                HStack(spacing: 8) {
                    Group {
                        if let icon = ProcessMonitor.icon(for: process.pid) {
                            Image(nsImage: icon).resizable()
                        } else {
                            Image(systemName: "gearshape").foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 16, height: 16)
                    Text(process.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(value(process)).monospacedDigit().foregroundStyle(.secondary)
                    Menu {
                        Button("Quit \(process.name)") { ProcessMonitor.shared.quit(process) }
                        Button("Force Quit \(process.name)…") { confirmForceQuit = process }
                    } label: {
                        Image(systemName: "xmark.circle")
                    } primaryAction: {
                        ProcessMonitor.shared.quit(process)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Quit (click) · more options (hold)")
                }
                .font(.callout)
            }
            if let footnote {
                Text(footnote).font(.caption2).foregroundStyle(.secondary).padding(.top, 2)
            }
        }
        .alert("Force quit \(confirmForceQuit?.name ?? "")?", isPresented: Binding(
            get: { confirmForceQuit != nil },
            set: { if !$0 { confirmForceQuit = nil } }
        )) {
            Button("Force Quit", role: .destructive) {
                if let process = confirmForceQuit { ProcessMonitor.shared.forceQuit(process) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Unsaved changes will be lost.")
        }
    }
}

struct DetailFooter: View {
    var body: some View {
        HStack {
            Button("Open MacNic") { AppWindows.showMain() }
            Spacer()
            Button("Quit MacNic") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .font(.callout)
    }
}
