import AppKit
import SwiftUI

/// macOS's own charge limit (System Settings → Battery → Charging), read-only.
/// macOS 26 stores it as a "manualChargeLimit" policy; only System Settings can change it.
enum ChargeLimit {
    private static let path = "/Library/Preferences/com.apple.powerd.charging.plist"

    /// The limit in percent, or nil when macOS charges to 100%.
    static func current() -> Int? {
        guard let data = FileManager.default.contents(atPath: path),
              let outer = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let inner = outer["policies"] as? Data,
              let archive = try? PropertyListSerialization.propertyList(from: inner, format: nil) as? [String: Any],
              let objects = archive["$objects"] as? [Any] else { return nil }
        for case let object as [String: Any] in objects {
            if let limit = object["soclimit"] as? Int, limit > 0, limit < 100 { return limit }
        }
        return nil
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Whether the battery is currently being held at the limit.
    static func isHolding(_ battery: BatteryInfo, limit: Int?) -> Bool {
        guard let limit else { return false }
        return battery.onAC && !battery.isCharging && Int((battery.level * 100).rounded()) >= limit - 1
    }
}

/// Charge limit section for the Battery page, with the "why" explained.
struct ChargeLimitSection: View {
    let battery: BatteryInfo
    @ObservedObject private var monitor = ChargeLimitMonitor.shared
    private var limit: Int? { monitor.limit }

    var body: some View {
        Section {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    if let limit {
                        Text("Charging stops at \(limit)%").fontWeight(.medium)
                        Text(ChargeLimit.isHolding(battery, limit: limit)
                             ? "Holding at \(limit)% right now, so the battery isn't charging."
                             : "macOS stops charging when the battery reaches \(limit)%.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Charging to 100%").fontWeight(.medium)
                        Text("No charge limit is set.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(limit == nil ? "Set a Limit…" : "Change…") { ChargeLimit.openSettings() }
            }
            FullChargeControl()
            Text("The limit is a macOS setting (System Settings → Battery → Charging). Apple only lets System Settings change it, so the buttons open it there.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } header: {
            Text("Charge limit")
        }

        Section {
            VStack(alignment: .leading, spacing: 8) {
                WhyRow(icon: "battery.100percent.bolt",
                       text: "Batteries wear out fastest when they sit at 100%, especially when warm. That's exactly what happens to a Mac left plugged in all day.")
                WhyRow(icon: "leaf",
                       text: "Stopping around 80% puts much less strain on the battery, so it keeps more of its original capacity over the years.")
                WhyRow(icon: "clock",
                       text: "The trade-off is roughly 20% less battery time when you unplug. Raise the limit to 100% before a day away from a charger.")
                WhyRow(icon: "checkmark.circle",
                       text: "Best for Macs that are plugged in most of the time, like at a desk.")
            }
            .padding(.vertical, 2)
        } header: {
            Text("Why limit charging?")
        }
    }
}

private struct WhyRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundStyle(.green).frame(width: 18)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}
