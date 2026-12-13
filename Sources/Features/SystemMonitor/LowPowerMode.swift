import Foundation
import SwiftUI

/// Reads and changes macOS's Low Power Mode. Changing it needs an administrator password.
enum LowPowerMode {
    static var isEnabled: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    /// Asks macOS for an administrator password, then sets Low Power Mode.
    /// Calls back on the main thread with the resulting state.
    static func set(_ on: Bool, completion: @escaping (Bool) -> Void) {
        let script = "do shell script \"/usr/bin/pmset -a lowpowermode \(on ? 1 : 0)\" with prompt \"MacPilot wants to turn Low Power Mode \(on ? "on" : "off").\" with administrator privileges"
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            try? process.run()
            process.waitUntilExit()
            DispatchQueue.main.async { completion(isEnabled) }
        }
    }
}

/// Switch for the battery panel.
struct LowPowerModeRow: View {
    @State private var enabled = LowPowerMode.isEnabled
    @State private var busy = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("Low Power Mode")
                Text("Asks for your password to change").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if busy { ProgressView().controlSize(.small) }
            Toggle("Low Power Mode", isOn: Binding(
                get: { enabled },
                set: { newValue in
                    busy = true
                    LowPowerMode.set(newValue) { result in
                        enabled = result
                        busy = false
                    }
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .disabled(busy)
        }
        .font(.callout)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in
            enabled = LowPowerMode.isEnabled
        }
    }
}
