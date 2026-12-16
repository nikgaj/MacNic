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
    @AppStorage(MousePrefs.customTrackpadSpeed) private var customTrackpadSpeed = false
    @AppStorage(MousePrefs.trackpadSpeed) private var trackpadSpeed = 1.0
    @AppStorage(MousePrefs.trackpadScrollSpeed) private var trackpadScrollSpeed = 0.5

    var body: some View {
        Form {
            if !service.tapActive {
                Section {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading) {
                            Text("Accessibility permission needed").fontWeight(.semibold)
                            Text("Scroll settings work only after you allow MacNic under Privacy & Security → Accessibility.")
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
                        SpeedSlider(title: "Speed", value: $pointerSpeed, range: 0...1,
                                label: String(format: "%.2f×", MouseService.speedMultiplier(pointerSpeed)))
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
                Toggle("Custom pointer speed", isOn: $customTrackpadSpeed)
                    .onChange(of: customTrackpadSpeed) { on in
                        // Start from the speed the user is used to.
                        if on, UserDefaults.standard.persistentValue(MousePrefs.trackpadSpeed) == nil {
                            trackpadSpeed = MouseService.systemTrackpadSpeed
                        }
                    }
                if customTrackpadSpeed {
                    SpeedSlider(title: "Pointer speed", value: $trackpadSpeed, range: 0...MouseService.maxTrackpadSpeed,
                                label: String(format: "%.1f", trackpadSpeed))
                }
                if service.trackpads.isEmpty {
                    Text("No trackpad active. A MacBook's own trackpad is off while the lid is closed.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Connected: " + service.trackpads.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Click pressure, tap to click and gestures")
                        Text("These are macOS's own settings.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open Trackpad Settings…", action: MouseService.openTrackpadSettings)
                }
            } header: {
                Text("Trackpad")
            } footer: {
                Text("The fastest speed in System Settings is 3. Here you can go up to 5. Turning this off brings back your macOS speed.")
            }

            Section {
                SpeedSlider(title: "Scrolling speed", value: $trackpadScrollSpeed, range: 0...1,
                            label: String(format: "%.2f×", MouseService.speedMultiplier(trackpadScrollSpeed)),
                            reset: trackpadScrollSpeed == 0.5 ? nil : { trackpadScrollSpeed = 0.5 })
                Toggle("Reverse scrolling", isOn: $reverseTrackpad)
            } header: {
                Text("Trackpad and Magic Mouse scrolling")
            } footer: {
                Text("1.00× is the normal macOS speed. Reverse flips the direction set in System Settings, for these devices only.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Mouse & Trackpad")
    }
}

private struct SpeedSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String
    var reset: (() -> Void)?

    var body: some View {
        HStack {
            Text(title)
            Slider(value: $value, in: range) {
                Text(title)
            } minimumValueLabel: {
                Image(systemName: "tortoise")
            } maximumValueLabel: {
                Image(systemName: "hare")
            }
            .labelsHidden()
            Text(label)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
            if let reset {
                Button(action: reset) { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless)
                    .help("Back to normal speed")
            }
        }
    }
}

private extension UserDefaults {
    /// The value the user saved, ignoring registered defaults.
    func persistentValue(_ key: String) -> Any? {
        Bundle.main.bundleIdentifier.flatMap { persistentDomain(forName: $0) }?[key]
    }
}
