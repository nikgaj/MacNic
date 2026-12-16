import SwiftUI

struct MouseTrackpadView: View {
    @EnvironmentObject private var service: MouseService

    @AppStorage(MousePrefs.reverseVertical) private var reverseVertical = true
    @AppStorage(MousePrefs.reverseHorizontal) private var reverseHorizontal = false
    @AppStorage(MousePrefs.reverseTrackpad) private var reverseTrackpad = false
    @AppStorage(MousePrefs.linearScroll) private var linearScroll = false
    @AppStorage(MousePrefs.scrollLines) private var scrollLines = 3
    @AppStorage(MousePrefs.disableAcceleration) private var disableAcceleration = false
    @AppStorage(MousePrefs.pointerSpeed) private var pointerSpeed = 0.5

    var body: some View {
        Form {
            if !service.tapActive {
                Section {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading) {
                            Text("Accessibility permission needed").fontWeight(.semibold)
                            Text("Scroll settings work only after you allow MacPilot under Privacy & Security → Accessibility.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Grant…") { ClipboardService.requestAccessibility() }
                    }
                }
            }

            Section {
                Toggle("Reverse vertical scrolling", isOn: $reverseVertical)
                Toggle("Reverse horizontal scrolling", isOn: $reverseHorizontal)
                Toggle("Fixed scroll distance (no wheel acceleration)", isOn: $linearScroll)
                if linearScroll {
                    Stepper("Lines per notch: \(scrollLines)", value: $scrollLines, in: 1...20)
                }
            } header: {
                Text("Mouse wheel")
            } footer: {
                Text("Applies only to mice with a scroll wheel, so your trackpad keeps natural scrolling.")
            }

            Section {
                Toggle("Turn off pointer acceleration", isOn: $disableAcceleration)
                if disableAcceleration && MouseService.supportsPointerSpeed {
                    HStack {
                        Text("Speed")
                        Slider(value: $pointerSpeed, in: 0...1) {
                            Text("Speed")
                        } minimumValueLabel: {
                            Image(systemName: "tortoise")
                        } maximumValueLabel: {
                            Image(systemName: "hare")
                        }
                        .labelsHidden()
                        Text(String(format: "%.2f×", MouseService.speedMultiplier(pointerSpeed)))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                if service.mice.isEmpty {
                    Text("No mouse connected").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Connected: " + service.mice.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Pointer")
            }

            Section {
                Toggle("Reverse trackpad and Magic Mouse scrolling", isOn: $reverseTrackpad)
            } header: {
                Text("Trackpad")
            } footer: {
                Text("Flips the direction set in System Settings, for these devices only.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Mouse & Trackpad")
    }
}
