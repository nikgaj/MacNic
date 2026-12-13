import SwiftUI
import IOKit
import IOKit.ps

/// Extra battery facts from the battery controller (cheap to read).
struct BatteryDetails {
    var cycleCount: Int?
    var healthPercent: Int?
    /// Degrees Celsius.
    var temperature: Double?
    /// Watts; positive while charging, negative while running on battery.
    var power: Double?
    var adapterWatts: Int?

    static var hasBattery: Bool {
        IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery")).releasingNonZero
    }

    static func read() -> BatteryDetails {
        var details = BatteryDetails()
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            func int(_ key: String) -> Int? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
            }
            details.cycleCount = int("CycleCount")
            if let maxCapacity = int("AppleRawMaxCapacity") ?? int("NominalChargeCapacity"),
               let design = int("DesignCapacity"), design > 0 {
                details.healthPercent = min(100, Int((Double(maxCapacity) / Double(design) * 100).rounded()))
            }
            if let raw = int("Temperature") { details.temperature = Double(raw) / 100 }
            if let millivolts = int("Voltage"), let milliamps = int("InstantAmperage") ?? int("Amperage") {
                // Amperage is reported as an unsigned 64-bit value; reinterpret negative numbers.
                let amps = Double(Int64(truncatingIfNeeded: milliamps)) / 1000
                details.power = Double(millivolts) / 1000 * amps
            }
        }
        if let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
            details.adapterWatts = adapter[kIOPSPowerAdapterWattsKey] as? Int
        }
        return details
    }
}

private extension io_service_t {
    /// True if the service exists; releases it.
    var releasingNonZero: Bool {
        guard self != 0 else { return false }
        IOObjectRelease(self)
        return true
    }
}

/// The Battery page.
struct BatteryView: View {
    @EnvironmentObject private var monitor: SystemMonitor

    var body: some View {
        let details = BatteryDetails.read()
        Group {
            if let battery = monitor.snapshot.battery {
                Form {
                    Section {
                        HStack(spacing: Spacing.large) {
                            BatteryGlyph(level: battery.level, charging: battery.isCharging || battery.onAC && battery.level < 1)
                                .foregroundStyle(battery.level <= 0.1 ? .red : battery.level <= 0.2 ? .orange : .green)
                                .scaleEffect(2.4)
                                .frame(width: 70, height: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(StatFormat.percent(battery.level))
                                    .font(.system(size: 34, weight: .semibold).monospacedDigit())
                                Text(Self.status(battery)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }

                    Section("Status") {
                        DetailRow("Power source", battery.onAC ? "Power adapter" : "Battery")
                        if let minutes = battery.minutesRemaining {
                            DetailRow(battery.isCharging ? "Until full" : "Time left", StatFormat.duration(minutes: minutes))
                        }
                        if let watts = details.adapterWatts, battery.onAC {
                            DetailRow("Charger", "\(watts) W")
                        }
                        if let power = details.power, abs(power) >= 0.1 {
                            DetailRow(power > 0 ? "Charging at" : "Using", String(format: "%.1f W", abs(power)))
                        }
                    }

                    Section("Health") {
                        if let health = details.healthPercent {
                            BatteryHealthCard(rating: BatteryHealthRating(capacity: health), cycles: details.cycleCount)
                            DetailRow("Maximum capacity", "\(health)%")
                        }
                        if let cycles = details.cycleCount {
                            DetailRow("Cycle count", "\(cycles)")
                        }
                        if let temperature = details.temperature {
                            DetailRow("Temperature", String(format: "%.1f °C", temperature))
                        }
                    }

                    ChargeLimitSection(battery: battery)

                    Section {
                        LowPowerModeRow()
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("More battery options")
                                Text("Optimized charging, charge limit and more are in System Settings.")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Battery Settings…") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                    } header: {
                        Text("Energy")
                    }
                }
                .formStyle(.grouped)
            } else {
                Text("This Mac has no battery.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Battery")
    }

    private static func status(_ battery: BatteryInfo) -> String {
        if battery.isCharging { return "Charging" }
        if battery.onAC {
            if battery.level >= 0.99 { return "Fully charged" }
            if let limit = ChargeLimit.current(), ChargeLimit.isHolding(battery, limit: limit) {
                return "Plugged in, holding at \(limit)% (charge limit)"
            }
            return "On power adapter, not charging"
        }
        return "On battery"
    }
}

// MARK: - Health rating

/// A plain-language rating of battery health, from maximum capacity.
enum BatteryHealthRating {
    case good, worn, replace

    /// Apple designs MacBook batteries to keep 80% of their capacity for 1,000 cycles.
    static let ratedCycles = 1000

    init(capacity: Int) {
        switch capacity {
        case 80...: self = .good
        case 70..<80: self = .worn
        default: self = .replace
        }
    }

    var title: String {
        switch self {
        case .good: return "Good"
        case .worn: return "Worn"
        case .replace: return "Replace soon"
        }
    }

    var color: Color {
        switch self {
        case .good: return .green
        case .worn: return .orange
        case .replace: return .red
        }
    }

    var icon: String {
        switch self {
        case .good: return "checkmark.seal.fill"
        case .worn: return "exclamationmark.triangle.fill"
        case .replace: return "xmark.octagon.fill"
        }
    }

    var summary: String {
        switch self {
        case .good: return "Your battery is healthy."
        case .worn: return "Your battery holds noticeably less charge than when it was new."
        case .replace: return "Your battery has lost a lot of its capacity."
        }
    }

    /// What to do in this state.
    var advice: [String] {
        switch self {
        case .good:
            return [
                "No action needed.",
                "To keep it that way: leave the charge limit on if your Mac is usually plugged in, and keep it out of heat (direct sun, a hot car, charging under a blanket).",
            ]
        case .worn:
            return [
                "Expect shorter battery life than you're used to. It's still safe to use.",
                "Slow further wear: keep the charge limit on, avoid heat, and try not to run the battery down to 0% often.",
                "Start planning a battery replacement once battery life no longer gets you through your day.",
            ]
        case .replace:
            return [
                "Battery life will be short, and your Mac may slow down under heavy work or shut down suddenly when unplugged.",
                "Back up your Mac (Time Machine or iCloud) so a sudden shutdown can't cost you work.",
                "Get the battery replaced at Apple or an Apple Authorized Service Provider. Check whether your Mac is still covered by warranty or AppleCare first.",
                "macOS's own verdict is in System Settings → Battery → Battery Health (the ⓘ button). “Service Recommended” there confirms it.",
            ]
        }
    }
}

/// Health status with advice, shown on the Battery page.
struct BatteryHealthCard: View {
    let rating: BatteryHealthRating
    let cycles: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: rating.icon)
                    .font(.title2)
                    .foregroundStyle(rating.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Battery health: \(rating.title)").fontWeight(.semibold)
                    Text(rating.summary).font(.callout).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(rating.advice, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(.secondary)
                        Text(line).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let cycles, cycles >= BatteryHealthRating.ratedCycles {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(.secondary)
                        Text("The battery has done \(cycles) charge cycles, past the \(BatteryHealthRating.ratedCycles) Apple rates it for, so expect capacity to drop faster from here.")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if rating != .good {
                Button("Open Battery Health in System Settings…") { ChargeLimit.openSettings() }
                    .controlSize(.small)
            }
            Text("Good: 80% capacity or more · Worn: 70–79% · Replace soon: under 70%")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rating.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(rating.color.opacity(0.4)))
    }
}

/// Collapsible health details for the menu bar's battery panel.
struct BatteryHealthDisclosure: View {
    @State private var expanded = false

    var body: some View {
        let details = BatteryDetails.read()
        let rating = details.healthPercent.map(BatteryHealthRating.init(capacity:))
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack {
                    Text("Battery health").foregroundStyle(.secondary)
                    Spacer()
                    if let rating {
                        Circle().fill(rating.color).frame(width: 7, height: 7)
                        Text(rating.title)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.callout)

            if expanded {
                if let health = details.healthPercent { DetailRow("Maximum capacity", "\(health)%") }
                if let cycles = details.cycleCount { DetailRow("Cycle count", "\(cycles)") }
                if let temperature = details.temperature { DetailRow("Temperature", String(format: "%.1f °C", temperature)) }
                Button("Details and advice…") { AppWindows.showMain(page: .battery) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
        }
    }
}
