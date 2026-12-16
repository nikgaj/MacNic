import SwiftUI
import Charts
import UniformTypeIdentifiers

/// Live stats. Click a card to see its details (and top processes) below.
struct StatsView: View {
    @EnvironmentObject private var monitor: SystemMonitor
    @State private var selected: MenuBarModule = .cpu

    var body: some View {
        let s = monitor.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.large) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: Spacing.medium)], spacing: Spacing.medium) {
                    card(.cpu, value: StatFormat.percent(s.cpuUsage), detail: "\(ProcessInfo.processInfo.activeProcessorCount) cores") {
                        HistoryChart(values: monitor.cpuHistory, tint: .blue)
                    }
                    if let gpu = s.gpuUsage {
                        card(.gpu, value: StatFormat.percent(gpu), detail: "Utilization") {
                            HistoryChart(values: monitor.gpuHistory, tint: .orange)
                        }
                    }
                    card(.memory, value: StatFormat.percent(s.memoryUsage), detail: "\(StatFormat.bytes(s.memoryUsed)) of \(StatFormat.bytes(s.memoryTotal))") {
                        HistoryChart(values: monitor.memoryHistory, tint: .purple)
                    }
                    card(.network, value: "↓ \(StatFormat.rate(s.networkIn))", detail: "↑ \(StatFormat.rate(s.networkOut))") {
                        EmptyView()
                    }
                    card(.disk, value: StatFormat.percent(s.diskUsage), detail: "\(StatFormat.bytes(max(0, s.diskTotal - s.diskUsed))) free") {
                        ProgressView(value: s.diskUsage).tint(s.diskUsage > 0.9 ? .red : .accentColor)
                    }
                    if let battery = s.battery {
                        card(.battery, value: StatFormat.percent(battery.level), detail: battery.isCharging ? "Charging" : battery.onAC ? "On power adapter" : "On battery") {
                            ProgressView(value: battery.level).tint(battery.level < 0.2 ? .red : .green)
                        }
                    }
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        ModuleDetailHeader(module: selected)
                        ModuleDetailContent(module: selected)
                            .id(selected)
                    }
                    .padding(6)
                }
            }
            .padding(Spacing.large)
        }
        .navigationTitle("Stats")
    }

    private func card<Accessory: View>(_ module: MenuBarModule, value: String, detail: String,
                                       @ViewBuilder accessory: () -> Accessory) -> some View {
        StatCard(title: module.title, value: value, detail: detail, selected: selected == module,
                 valueColor: module == .network ? MenuBarColors.download : .primary,
                 detailColor: module == .network ? MenuBarColors.upload : .secondary, accessory: accessory)
            .contentShape(Rectangle())
            .onTapGesture { selected = module }
            .help("Show \(module.title) details")
    }
}

/// The menu bar editor on its own page.
struct MenuBarSettingsView: View {
    @EnvironmentObject private var monitor: SystemMonitor
    @ObservedObject private var layout = MenuBarConfigStore.shared

    var body: some View {
        ScrollView {
            MenuBarEditor(config: $layout.config, data: MenuBarData(monitor: monitor))
                .padding(Spacing.large)
        }
        .navigationTitle("Menu Bar")
    }
}

// MARK: - Menu bar editor

private struct MenuBarEditor: View {
    @Binding var config: MenuBarConfig
    let data: MenuBarData

    @State private var selected: MenuBarModule?
    @State private var dragging: MenuBarModule?
    @State private var darkPreview = true

    private var visible: [MenuBarModule] { config.visibleModules.filter(data.isAvailable) }
    private var hidden: [MenuBarModule] { config.order.filter { !visible.contains($0) } }
    private var current: MenuBarModule? { selected ?? visible.first }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {

            ColorfulModeToggle(isOn: $config.isColorful)

            HStack(spacing: Spacing.large) {
                Picker("Layout", selection: $config.layout) {
                    ForEach(MenuBarLayout.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 300)
                if config.layout == .separate {
                    Toggle("Show MacNic icon", isOn: $config.showAppIcon)
                        .help("A small icon for screenshots, brightness and dark mode. Shown anyway when no stats are visible.")
                }
            }

            preview
            arrange
            if let current { itemSettings(current) }
            appearance
        }
    }

    // MARK: Exact preview

    private var preview: some View {
        let palette = MenuBarPalette(base: darkPreview ? .white : .black, colored: config.colorMode == .colored)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Preview").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Picker("Appearance", selection: $darkPreview) {
                    Text("Light").tag(false)
                    Text("Dark").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)
            }
            HStack(spacing: 0) {
                Spacer()
                HStack(spacing: 14) {
                    if visible.isEmpty {
                        appIcon(palette)
                    } else if config.layout == .combined {
                        MenuBarStatsView(config: config, data: data, palette: palette)
                    } else {
                        ForEach(visible) { module in
                            MenuBarItemView(module: module, config: config, data: data, palette: palette)
                        }
                        if config.showAppIcon { appIcon(palette) }
                    }
                    // Stand-ins for the system's own items, for scale.
                    Image(systemName: "wifi").foregroundStyle(palette.base.opacity(0.5))
                    Text("Sun 22:41").font(.system(size: 13)).foregroundStyle(palette.base.opacity(0.5))
                }
                .padding(.horizontal, 12)
                .frame(height: 26)
            }
            .background(darkPreview ? Color(white: 0.14) : Color(white: 0.94), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
        }
    }

    private func appIcon(_ palette: MenuBarPalette) -> some View {
        Image(systemName: "gauge.with.dots.needle.33percent").foregroundStyle(palette.base)
    }

    // MARK: Arrange

    private var arrange: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Showing, left to right — drag to reorder, click to edit")
                .font(.caption).foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if visible.isEmpty {
                        Text("Nothing is showing. Click an item below to add it.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 18)
                    }
                    ForEach(Array(visible.enumerated()), id: \.element) { index, module in
                        tile(module, number: index + 1)
                    }
                }
                .padding(2)
            }

            if !hidden.isEmpty {
                HStack(spacing: 6) {
                    Text("Hidden:").font(.caption).foregroundStyle(.secondary)
                    ForEach(hidden) { module in
                        let available = data.isAvailable(module)
                        Button {
                            config.enabled.insert(module)
                            selected = module
                        } label: {
                            Label(module.title, systemImage: available ? "plus" : "nosign")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!available)
                        .help(available ? "Show \(module.title) in the menu bar" : "\(module.title) isn't available on this Mac")
                    }
                }
            }
        }
    }

    private func tile(_ module: MenuBarModule, number: Int) -> some View {
        let isSelected = current == module
        return VStack(spacing: 6) {
            MenuBarItemView(module: module, config: config, data: data,
                            palette: MenuBarPalette(base: .primary, colored: config.colorMode == .colored))
                .frame(minWidth: 44, minHeight: 26)
            Text("\(number) · \(module.title)")
                .font(.caption2)
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(isSelected ? 0.9 : 0.4), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2))
        .opacity(dragging == module ? 0.4 : 1)
        .contentShape(Rectangle())
        .onTapGesture { selected = module }
        .onDrag {
            dragging = module
            return NSItemProvider(object: module.rawValue as NSString)
        }
        .onDrop(of: [.text], delegate: TileDropDelegate(target: module, dragging: $dragging, config: $config))
        .help("Drag to move · click to edit")
    }

    // MARK: Per-item settings

    private func itemSettings(_ module: MenuBarModule) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(module.title, systemImage: module.systemImage).font(.headline)
                    Spacer()
                    Button { config.move(module, by: -1) } label: { Image(systemName: "chevron.left") }
                        .disabled(visible.first == module || !visible.contains(module))
                        .help("Move left")
                    Button { config.move(module, by: 1) } label: { Image(systemName: "chevron.right") }
                        .disabled(visible.last == module || !visible.contains(module))
                        .help("Move right")
                    Button(role: .destructive) {
                        config.enabled.remove(module)
                        selected = nil
                    } label: { Label("Hide", systemImage: "eye.slash") }
                }

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                    GridRow {
                        Text("Style").foregroundStyle(.secondary)
                        styleMenu(module).frame(maxWidth: 260)
                    }
                    if module != .battery && !(module == .network && config.networkStyle == .both) {
                        GridRow {
                            Text("Label").foregroundStyle(.secondary)
                            TextField(module.shortLabel, text: labelBinding(module))
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 160)
                                .help("Text shown with “Label” styles. Leave empty for the default.")
                        }
                    }
                    if config.isColorful && module.hasThreshold {
                        GridRow {
                            ColorDot(color: MenuBarColors.warning, label: module.lowerIsWorse ? "Orange at or below" : "Orange from")
                            levelSlider(module, critical: false)
                        }
                        GridRow {
                            ColorDot(color: MenuBarColors.critical, label: module.lowerIsWorse ? "Red at or below" : "Red from")
                            levelSlider(module, critical: true)
                        }
                    }
                    if module == .battery {
                        GridRow {
                            Text("Extras").foregroundStyle(.secondary)
                            Toggle("Show time remaining", isOn: $config.batteryShowTime)
                        }
                    }
                    if module == .network {
                        GridRow {
                            Text("Units").foregroundStyle(.secondary)
                            Picker("Units", selection: $config.networkBits) {
                                Text("Bytes (MB/s)").tag(false)
                                Text("Bits (Mbps)").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(maxWidth: 220)
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    @ViewBuilder
    private func styleMenu(_ module: MenuBarModule) -> some View {
        switch module {
        case .cpu, .gpu, .memory, .disk:
            Picker("Style", selection: Binding(
                get: { config.gaugeStyle(for: module) },
                set: { config.setGaugeStyle($0, for: module) }
            )) {
                ForEach(module.gaugeStyles) { Text($0.title).tag($0) }
            }
            .labelsHidden()
        case .network:
            Picker("Style", selection: $config.networkStyle) {
                ForEach(NetworkStyle.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
        case .battery:
            Picker("Style", selection: $config.batteryStyle) {
                ForEach(BatteryStyle.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
        }
    }

    private func labelBinding(_ module: MenuBarModule) -> Binding<String> {
        Binding(
            get: { config.customLabels[module.rawValue] ?? "" },
            set: { config.customLabels[module.rawValue] = String($0.prefix(6)) }
        )
    }

    /// Slider for the orange or red level. Keeps the two levels in the right order.
    private func levelSlider(_ module: MenuBarModule, critical: Bool) -> some View {
        let range: ClosedRange<Double> = module.lowerIsWorse ? 0.05...0.5 : 0.3...1
        let binding = Binding<Double>(
            get: { critical ? config.critical(for: module) : config.warning(for: module) },
            set: { newValue in
                let value = (newValue * 100).rounded() / 100
                if critical {
                    config.criticalThresholds[module.rawValue] = value
                    // Red must be past orange.
                    let warning = config.warning(for: module)
                    if module.lowerIsWorse ? value > warning : value < warning { config.thresholds[module.rawValue] = value }
                } else {
                    config.thresholds[module.rawValue] = value
                    let critical = config.critical(for: module)
                    if module.lowerIsWorse ? value < critical : value > critical { config.criticalThresholds[module.rawValue] = value }
                }
            }
        )
        return HStack {
            Slider(value: binding, in: range).frame(maxWidth: 200)
            Text(StatFormat.percent(binding.wrappedValue))
                .monospacedDigit().frame(width: 40, alignment: .trailing)
        }
    }

    // MARK: Appearance

    private var appearance: some View {
        GroupBox("Appearance") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Text("Labels").foregroundStyle(.secondary)
                    Picker("Labels", selection: $config.labelStyle) {
                        ForEach(LabelStyle.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 260)
                }
                GridRow {
                    Text("Text size").foregroundStyle(.secondary)
                    Picker("Text size", selection: $config.fontSize) {
                        ForEach(FontSizeOption.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 260)
                }
                GridRow {
                    Text("Weight").foregroundStyle(.secondary)
                    Picker("Weight", selection: $config.fontWeight) {
                        ForEach(FontWeightOption.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 320)
                }
                GridRow {
                    Text("Font").foregroundStyle(.secondary)
                    Toggle("Rounded", isOn: $config.roundedFont)
                }
                if config.layout == .combined {
                    GridRow {
                        Text("Spacing").foregroundStyle(.secondary)
                        HStack {
                            Slider(value: $config.spacing, in: 3...20, step: 1).frame(maxWidth: 200)
                            Text("\(Int(config.spacing)) pt").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    GridRow {
                        Text("Separators").foregroundStyle(.secondary)
                        Toggle("Thin line between items", isOn: $config.separators)
                    }
                }
                GridRow {
                    Text("Update every").foregroundStyle(.secondary)
                    Picker("Update every", selection: $config.updateInterval) {
                        Text("1 s").tag(1.0)
                        Text("2 s").tag(2.0)
                        Text("3 s").tag(3.0)
                        Text("5 s").tag(5.0)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 220)
                    .help("Less often uses less energy.")
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Reorders tiles while one is dragged over another.
private struct TileDropDelegate: DropDelegate {
    let target: MenuBarModule
    @Binding var dragging: MenuBarModule?
    @Binding var config: MenuBarConfig

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target,
              let from = config.order.firstIndex(of: dragging),
              let to = config.order.firstIndex(of: target) else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            if from > to {
                config.move(dragging, before: target)
            } else {
                config.move(dragging, after: target)
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

// MARK: - Cards

struct StatCard<Accessory: View>: View {
    let title: String
    let value: String
    let detail: String
    var selected = false
    var valueColor = Color.primary
    var detailColor = Color.secondary
    @ViewBuilder var accessory: Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(title).font(.caption).foregroundStyle(.secondary).textCase(.uppercase)
            Text(value).font(.title2.monospacedDigit()).fontWeight(.semibold).foregroundStyle(valueColor)
            Text(detail).font(.callout.monospacedDigit()).foregroundStyle(detailColor)
            accessory
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.medium)
        .background(.quaternary.opacity(selected ? 0.9 : 0.5), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
    }
}

struct HistoryChart: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        Chart(Array(values.enumerated()), id: \.offset) { index, value in
            AreaMark(x: .value("t", index), y: .value("v", value))
                .foregroundStyle(tint.opacity(0.25))
            LineMark(x: .value("t", index), y: .value("v", value))
                .foregroundStyle(tint)
        }
        .chartYScale(domain: 0...1)
        .chartXScale(domain: 0...(SystemMonitor.historyLength - 1))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 50)
    }
}

// MARK: - Colorful mode

/// The on/off switch for colorful mode, with a legend of what the colors mean.
struct ColorfulModeToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $isOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Colorful mode").fontWeight(.medium)
                    Text(isOn
                         ? "Stats are colored by state. Turn off for the basic look that matches the menu bar."
                         : "Basic look: stats match the menu bar's own color.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            if isOn {
                HStack(spacing: 14) {
                    ColorDot(color: MenuBarColors.good, label: "Good")
                    ColorDot(color: MenuBarColors.warning, label: "Getting high / battery low")
                    ColorDot(color: MenuBarColors.critical, label: "Critical")
                    ColorDot(color: MenuBarColors.download, label: "Download")
                    ColorDot(color: MenuBarColors.upload, label: "Upload")
                }
                .font(.caption)
            }
        }
    }
}

struct ColorDot: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).foregroundStyle(.secondary)
        }
    }
}
