import SwiftUI
import Combine

enum MenuBarModule: String, Codable, CaseIterable, Identifiable {
    case cpu, gpu, memory, network, disk, battery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "Memory"
        case .network: return "Network"
        case .disk: return "Disk"
        case .battery: return "Battery"
        }
    }

    /// Default short label shown in the menu bar.
    var shortLabel: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "RAM"
        case .network: return "NET"
        case .disk: return "SSD"
        case .battery: return "BAT"
        }
    }

    var systemImage: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu: return "cpu.fill"
        case .memory: return "memorychip"
        case .network: return "network"
        case .disk: return "internaldrive"
        case .battery: return "battery.75percent"
        }
    }

    var gaugeStyles: [GaugeStyle] {
        switch self {
        case .cpu, .gpu: return [.percent, .bar, .graph, .barAndPercent, .graphAndPercent]
        case .memory: return [.percent, .value, .bar, .graph, .barAndPercent, .graphAndPercent]
        case .disk: return [.percent, .value, .bar, .barAndPercent]
        case .network, .battery: return []
        }
    }

    /// Whether colorful mode colors this item by level (network has no good or bad level).
    var hasThreshold: Bool { self != .network }

    /// For battery, lower is worse: these are "low" and "critical" levels.
    var lowerIsWorse: Bool { self == .battery }

    /// Where green turns orange.
    var defaultWarning: Double {
        switch self {
        case .cpu, .gpu: return 0.6
        case .memory: return 0.7
        case .disk: return 0.8
        case .battery: return 0.2
        case .network: return 1
        }
    }

    /// Where orange turns red.
    var defaultCritical: Double {
        switch self {
        case .cpu, .gpu, .memory: return 0.85
        case .disk: return 0.9
        case .battery: return 0.1
        case .network: return 1
        }
    }
}

enum LabelStyle: String, Codable, CaseIterable, Identifiable {
    case stacked, inline, icon, none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stacked: return "Small label above value"
        case .inline: return "Label beside value"
        case .icon: return "Icon"
        case .none: return "Value only"
        }
    }
}

enum GaugeStyle: String, Codable, CaseIterable, Identifiable {
    case percent, value, bar, graph, barAndPercent, graphAndPercent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .percent: return "Percentage"
        case .value: return "Used (GB)"
        case .bar: return "Bar"
        case .graph: return "Graph"
        case .barAndPercent: return "Bar + percentage"
        case .graphAndPercent: return "Graph + percentage"
        }
    }

    var showsBar: Bool { self == .bar || self == .barAndPercent }
    var showsGraph: Bool { self == .graph || self == .graphAndPercent }
    var showsPercent: Bool { self == .percent || self == .barAndPercent || self == .graphAndPercent }
}

enum BatteryStyle: String, Codable, CaseIterable, Identifiable {
    case iconAndPercent, icon, percent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iconAndPercent: return "Icon + percentage"
        case .icon: return "Icon"
        case .percent: return "Percentage"
        }
    }
}

enum NetworkStyle: String, Codable, CaseIterable, Identifiable {
    case both, download, upload

    var id: String { rawValue }

    var title: String {
        switch self {
        case .both: return "Upload + download"
        case .download: return "Download only"
        case .upload: return "Upload only"
        }
    }
}

enum FontSizeOption: String, Codable, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    /// Size of values, by label style (stacked values must be smaller to fit).
    func valueSize(stacked: Bool) -> CGFloat {
        switch self {
        case .small: return stacked ? 9 : 10
        case .medium: return stacked ? 10 : 11
        case .large: return stacked ? 11 : 13
        }
    }

    var labelSize: CGFloat {
        switch self {
        case .small: return 6.5
        case .medium: return 7
        case .large: return 7.5
        }
    }
}

enum FontWeightOption: String, Codable, CaseIterable, Identifiable {
    case regular, medium, semibold, bold

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var weight: Font.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }
}

enum MenuBarLayout: String, Codable, CaseIterable, Identifiable {
    case separate, combined

    var id: String { rawValue }

    var title: String {
        switch self {
        case .separate: return "Separate items"
        case .combined: return "One combined item"
        }
    }
}

enum ColorMode: String, Codable, CaseIterable, Identifiable {
    case monochrome, colored

    var id: String { rawValue }

    var title: String {
        switch self {
        case .monochrome: return "Basic"
        case .colored: return "Colorful"
        }
    }
}

struct MenuBarConfig: Codable, Equatable {
    var order: [MenuBarModule] = [.network, .cpu, .gpu, .memory, .disk, .battery]
    var enabled: Set<MenuBarModule> = [.cpu, .memory, .battery]

    var layout: MenuBarLayout = .separate
    var showAppIcon = true

    // Look
    var labelStyle: LabelStyle = .stacked
    var fontSize: FontSizeOption = .medium
    var fontWeight: FontWeightOption = .semibold
    var roundedFont = false
    var spacing: Double = 9
    var separators = false
    var colorMode: ColorMode = .monochrome
    var updateInterval: Double = 2

    // Per item
    var cpuStyle: GaugeStyle = .percent
    var gpuStyle: GaugeStyle = .percent
    var memoryStyle: GaugeStyle = .percent
    var diskStyle: GaugeStyle = .percent
    var batteryStyle: BatteryStyle = .iconAndPercent
    var networkStyle: NetworkStyle = .both
    var batteryShowTime = false
    var networkBits = false
    var customLabels: [String: String] = [:]
    /// Warning (orange) levels per module.
    var thresholds: [String: Double] = [:]
    /// Critical (red) levels per module.
    var criticalThresholds: [String: Double] = [:]

    init() {}

    // Decodes every field optionally, so configs saved by older versions still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = MenuBarConfig.defaultValue
        order = try c.decodeIfPresent([MenuBarModule].self, forKey: .order) ?? d.order
        enabled = try c.decodeIfPresent(Set<MenuBarModule>.self, forKey: .enabled) ?? d.enabled
        layout = try c.decodeIfPresent(MenuBarLayout.self, forKey: .layout) ?? d.layout
        showAppIcon = try c.decodeIfPresent(Bool.self, forKey: .showAppIcon) ?? d.showAppIcon
        labelStyle = try c.decodeIfPresent(LabelStyle.self, forKey: .labelStyle) ?? d.labelStyle
        fontSize = try c.decodeIfPresent(FontSizeOption.self, forKey: .fontSize) ?? d.fontSize
        fontWeight = try c.decodeIfPresent(FontWeightOption.self, forKey: .fontWeight) ?? d.fontWeight
        roundedFont = try c.decodeIfPresent(Bool.self, forKey: .roundedFont) ?? d.roundedFont
        spacing = try c.decodeIfPresent(Double.self, forKey: .spacing) ?? d.spacing
        separators = try c.decodeIfPresent(Bool.self, forKey: .separators) ?? d.separators
        colorMode = try c.decodeIfPresent(ColorMode.self, forKey: .colorMode) ?? d.colorMode
        updateInterval = try c.decodeIfPresent(Double.self, forKey: .updateInterval) ?? d.updateInterval
        cpuStyle = try c.decodeIfPresent(GaugeStyle.self, forKey: .cpuStyle) ?? d.cpuStyle
        gpuStyle = try c.decodeIfPresent(GaugeStyle.self, forKey: .gpuStyle) ?? d.gpuStyle
        memoryStyle = try c.decodeIfPresent(GaugeStyle.self, forKey: .memoryStyle) ?? d.memoryStyle
        diskStyle = try c.decodeIfPresent(GaugeStyle.self, forKey: .diskStyle) ?? d.diskStyle
        batteryStyle = try c.decodeIfPresent(BatteryStyle.self, forKey: .batteryStyle) ?? d.batteryStyle
        networkStyle = try c.decodeIfPresent(NetworkStyle.self, forKey: .networkStyle) ?? d.networkStyle
        batteryShowTime = try c.decodeIfPresent(Bool.self, forKey: .batteryShowTime) ?? d.batteryShowTime
        networkBits = try c.decodeIfPresent(Bool.self, forKey: .networkBits) ?? d.networkBits
        customLabels = try c.decodeIfPresent([String: String].self, forKey: .customLabels) ?? d.customLabels
        thresholds = try c.decodeIfPresent([String: Double].self, forKey: .thresholds) ?? d.thresholds
        criticalThresholds = try c.decodeIfPresent([String: Double].self, forKey: .criticalThresholds) ?? d.criticalThresholds
    }

    static let defaultValue = MenuBarConfig()

    var visibleModules: [MenuBarModule] {
        order.filter { enabled.contains($0) }
    }

    var hiddenModules: [MenuBarModule] {
        order.filter { !enabled.contains($0) }
    }

    /// A copy showing only one module, for its own menu bar item.
    func only(_ module: MenuBarModule) -> MenuBarConfig {
        var copy = self
        copy.order = [module]
        copy.enabled = [module]
        return copy
    }

    func label(for module: MenuBarModule) -> String {
        let custom = customLabels[module.rawValue]?.trimmingCharacters(in: .whitespaces) ?? ""
        return custom.isEmpty ? module.shortLabel : custom
    }

    func warning(for module: MenuBarModule) -> Double {
        thresholds[module.rawValue] ?? module.defaultWarning
    }

    func critical(for module: MenuBarModule) -> Double {
        criticalThresholds[module.rawValue] ?? module.defaultCritical
    }

    var isColorful: Bool {
        get { colorMode == .colored }
        set { colorMode = newValue ? .colored : .monochrome }
    }

    func gaugeStyle(for module: MenuBarModule) -> GaugeStyle {
        switch module {
        case .cpu: return cpuStyle
        case .gpu: return gpuStyle
        case .memory: return memoryStyle
        case .disk: return diskStyle
        case .network, .battery: return .percent
        }
    }

    mutating func setGaugeStyle(_ style: GaugeStyle, for module: MenuBarModule) {
        switch module {
        case .cpu: cpuStyle = style
        case .gpu: gpuStyle = style
        case .memory: memoryStyle = style
        case .disk: diskStyle = style
        case .network, .battery: break
        }
    }

    /// Moves a module one step among the visible items.
    mutating func move(_ module: MenuBarModule, by offset: Int) {
        let visible = visibleModules
        guard let index = visible.firstIndex(of: module) else { return }
        let target = index + offset
        guard visible.indices.contains(target) else { return }
        move(module, before: offset < 0 ? visible[target] : nil, after: offset > 0 ? visible[target] : nil)
    }

    /// Places `module` right before or after another module in the overall order.
    mutating func move(_ module: MenuBarModule, before other: MenuBarModule? = nil, after another: MenuBarModule? = nil) {
        guard module != other, module != another, let from = order.firstIndex(of: module) else { return }
        order.remove(at: from)
        if let other, let index = order.firstIndex(of: other) {
            order.insert(module, at: index)
        } else if let another, let index = order.firstIndex(of: another) {
            order.insert(module, at: index + 1)
        } else {
            order.append(module)
        }
    }
}

/// Persists the menu bar layout.
final class MenuBarConfigStore: ObservableObject {
    static let shared = MenuBarConfigStore()
    private static let key = "monitor.menubar.config"

    @Published var config: MenuBarConfig {
        didSet {
            if let data = try? JSONEncoder().encode(config) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
        }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           var decoded = try? JSONDecoder().decode(MenuBarConfig.self, from: data) {
            // Add any modules introduced after the config was saved, hidden by default.
            for module in MenuBarModule.allCases where !decoded.order.contains(module) {
                decoded.order.append(module)
            }
            config = decoded
        } else {
            config = MenuBarConfig()
        }
    }

    func reset() {
        config = MenuBarConfig()
    }
}
