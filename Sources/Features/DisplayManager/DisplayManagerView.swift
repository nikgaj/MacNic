import SwiftUI

struct DisplayManagerView: View {
    @EnvironmentObject private var service: DisplayService

    var body: some View {
        Form {
            ForEach(service.displays) { display in
                Section {
                    BrightnessSlider(display: display)

                    ResolutionSlider(display: display)

                    Picker("Resolution", selection: modeBinding(for: display)) {
                        ForEach(display.resolutions) { mode in
                            Text(mode.resolutionLabel).tag(Optional(mode.resolutionKey))
                        }
                    }

                    RefreshRateRow(display: display)
                } header: {
                    HStack {
                        Text(display.name)
                        if display.isMain { Badge("Main") }
                        if display.isBuiltIn { Badge("Built-in") }
                    }
                } footer: {
                    if let mode = display.currentMode {
                        Text("Rendering at \(mode.pixelWidth) × \(mode.pixelHeight) pixels")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Displays")
        .toolbar {
            ToolbarItem {
                Button { service.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            }
        }
    }

    private func modeBinding(for display: DisplayInfo) -> Binding<String?> {
        Binding(
            get: { display.currentMode?.resolutionKey },
            set: { key in
                guard let mode = display.resolutions.first(where: { $0.resolutionKey == key }) else { return }
                service.setMode(mode, for: display.id)
            }
        )
    }
}

/// Refresh rates at the current resolution. With only one, it's shown as plain text.
struct RefreshRateRow: View {
    @EnvironmentObject private var service: DisplayService
    let display: DisplayInfo
    var compact = false

    var body: some View {
        let options = display.refreshOptions
        if let current = display.currentMode {
            if options.count > 1 {
                Picker("Refresh rate", selection: binding(options: options, current: current)) {
                    ForEach(options) { mode in
                        Text(mode.refreshLabel).tag(Optional(mode.id))
                    }
                }
                .controlSize(compact ? .small : .regular)
                .font(compact ? .caption : .body)
            } else {
                HStack {
                    Text("Refresh rate")
                    Spacer()
                    Text(current.refreshLabel).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(compact ? .caption : .body)
                .foregroundStyle(compact ? .secondary : .primary)
                .help("This display offers only one refresh rate at this resolution.")
            }
        }
    }

    private func binding(options: [DisplayModeOption], current: DisplayModeOption) -> Binding<Int32?> {
        Binding(
            get: { options.first { Int($0.refreshRate.rounded()) == Int(current.refreshRate.rounded()) }?.id },
            set: { id in
                guard let mode = options.first(where: { $0.id == id }) else { return }
                service.setMode(mode, for: display.id)
            }
        )
    }
}

struct BrightnessSlider: View {
    @EnvironmentObject private var service: DisplayService
    let display: DisplayInfo
    var compact = false
    var showsName = true

    var body: some View {
        let binding = Binding(
            get: { service.brightness[display.id] ?? 1 },
            set: { service.setBrightness($0, for: display.id) }
        )
        VStack(alignment: .leading, spacing: 4) {
            if compact && showsName {
                Text(display.name).foregroundStyle(.secondary)
            }
            HStack {
                Image(systemName: "sun.min")
                Slider(value: binding, in: 0...1)
                Image(systemName: "sun.max")
                if !compact {
                    Text(StatFormat.percent(binding.wrappedValue))
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }
            if !compact {
                Text(display.brightnessMethod.label).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct Badge: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.quaternary, in: Capsule())
    }
}

/// Slide between a display's resolutions, smallest (largest text) to biggest (more space).
/// Changes apply when the slider is released.
struct ResolutionSlider: View {
    @EnvironmentObject private var service: DisplayService
    let display: DisplayInfo
    var compact = false

    @State private var pending: Double?

    /// One mode per size, preferring the sharper HiDPI version, smallest first.
    private var steps: [DisplayModeOption] {
        var bySize: [String: DisplayModeOption] = [:]
        for mode in display.resolutions {
            let key = "\(mode.width)x\(mode.height)"
            if let existing = bySize[key], existing.isHiDPI || !mode.isHiDPI { continue }
            bySize[key] = mode
        }
        return bySize.values.sorted { ($0.width, $0.height) < ($1.width, $1.height) }
    }

    private var currentIndex: Int {
        guard let current = display.currentMode else { return 0 }
        return steps.firstIndex { $0.width == current.width && $0.height == current.height } ?? 0
    }

    var body: some View {
        let steps = self.steps
        if steps.count > 1 {
            let index = Int((pending ?? Double(currentIndex)).rounded())
            let shown = steps[min(max(index, 0), steps.count - 1)]
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "textformat.size.larger")
                        .help("Larger text")
                    Slider(
                        value: Binding(get: { pending ?? Double(currentIndex) }, set: { pending = $0 }),
                        in: 0...Double(steps.count - 1),
                        step: 1
                    ) { editing in
                        guard !editing, let pending else { return }
                        let target = steps[Int(pending.rounded())]
                        self.pending = nil
                        if target.id != display.currentMode?.id {
                            service.setMode(target, for: display.id)
                        }
                    }
                    Image(systemName: "textformat.size.smaller")
                        .help("More space")
                }
                HStack {
                    Text(shown.resolutionLabel).monospacedDigit()
                    if pending != nil && index != currentIndex {
                        Text("release to apply").foregroundStyle(.secondary)
                    }
                }
                .font(compact ? .caption : .callout)
                .foregroundStyle(compact ? .secondary : .primary)
            }
        }
    }
}
