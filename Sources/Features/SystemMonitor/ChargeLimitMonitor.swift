import AppKit
import SwiftUI
import UserNotifications

/// Tracks macOS's charge limit, and a temporary "charge to 100%" so MacPilot can remind
/// the user to put the limit back. (macOS only lets System Settings change the limit itself.)
final class ChargeLimitMonitor: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = ChargeLimitMonitor()

    /// Current macOS limit in percent, nil when charging to 100%.
    @Published private(set) var limit: Int? = ChargeLimit.current()
    /// The limit to go back to while a temporary full charge is active.
    @Published private(set) var restoreTo: Int?

    private let defaults = UserDefaults.standard
    private static let restoreKey = "chargeLimit.restoreTo"
    private static let remindedKey = "chargeLimit.reminded"
    private static let sawACKey = "chargeLimit.sawAC"

    var isTemporarilyFull: Bool { restoreTo != nil }

    private override init() {
        let saved = UserDefaults.standard.integer(forKey: Self.restoreKey)
        restoreTo = saved > 0 ? saved : nil
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    // MARK: Actions

    /// Remembers the current limit, asks for notification permission, and opens Battery Settings.
    func startFullCharge() {
        let target = limit ?? restoreTo ?? 80
        restoreTo = target
        defaults.set(target, forKey: Self.restoreKey)
        defaults.set(false, forKey: Self.remindedKey)
        defaults.set(false, forKey: Self.sawACKey)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        ChargeLimit.openSettings()
    }

    /// Stops reminding without changing anything.
    func cancelFullCharge() {
        restoreTo = nil
        [Self.restoreKey, Self.remindedKey, Self.sawACKey].forEach(defaults.removeObject(forKey:))
    }

    // MARK: Watching

    /// Called on every stats update.
    func check(battery: BatteryInfo?) {
        let current = ChargeLimit.current()
        if current != limit { limit = current }

        guard let target = restoreTo, let battery else { return }

        // The user put a limit back: done.
        if let current, current <= target {
            cancelFullCharge()
            return
        }
        guard current == nil else { return }

        if battery.onAC { defaults.set(true, forKey: Self.sawACKey) }
        let full = battery.level >= 0.99
        let unplugged = !battery.onAC && defaults.bool(forKey: Self.sawACKey)
        if (full || unplugged) && !defaults.bool(forKey: Self.remindedKey) {
            defaults.set(true, forKey: Self.remindedKey)
            remind(target: target, full: full)
        }
    }

    private func remind(target: Int, full: Bool) {
        let content = UNMutableNotificationContent()
        content.title = full ? "Battery full: set the limit back?" : "Unplugged: set the charge limit back?"
        content.body = "Your charge limit is off. Click to set it back to \(target)% in Battery Settings to protect your battery."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "chargeLimit.restore", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: Notifications

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async { ChargeLimit.openSettings() }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

/// "Charge to 100% now" control, used in the menu bar panel and on the Battery page.
struct FullChargeControl: View {
    @ObservedObject private var monitor = ChargeLimitMonitor.shared
    var compact = false

    var body: some View {
        if let target = monitor.restoreTo {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill").foregroundStyle(.green)
                    Text(monitor.limit == nil ? "Charging to 100% temporarily" : "Waiting for the limit to be lifted")
                        .fontWeight(.medium)
                }
                Text(monitor.limit == nil
                     ? "You'll get a reminder to set the limit back to \(target)% when the battery is full or you unplug."
                     : "Set Charge Limit to 100% in Battery Settings. MacPilot will remind you to set it back to \(target)% later.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(monitor.limit == nil ? "Set Back to \(target)%…" : "Open Battery Settings…") { ChargeLimit.openSettings() }
                    Button("Cancel Reminder") { monitor.cancelFullCharge() }
                }
                .controlSize(.small)
            }
            .font(compact ? .callout : .body)
        } else if let limit = monitor.limit {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Need a full charge soon?")
                    Text("Lift the \(limit)% limit for one charge. MacPilot reminds you to put it back.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Charge to 100%…") { monitor.startFullCharge() }
                    .controlSize(compact ? .small : .regular)
            }
            .font(compact ? .callout : .body)
        }
    }
}
