import SwiftUI
import AppKit

/// Everything the menu bar needs to draw.
struct MenuBarData {
    var snapshot: SystemSnapshot
    var cpuHistory: [Double]
    var memoryHistory: [Double]
    var gpuHistory: [Double]

    init(monitor: SystemMonitor) {
        snapshot = monitor.snapshot
        cpuHistory = monitor.cpuHistory
        memoryHistory = monitor.memoryHistory
        gpuHistory = monitor.gpuHistory
    }

    init(snapshot: SystemSnapshot, cpuHistory: [Double], memoryHistory: [Double], gpuHistory: [Double]) {
        self.snapshot = snapshot
        self.cpuHistory = cpuHistory
        self.memoryHistory = memoryHistory
        self.gpuHistory = gpuHistory
    }

    /// Whether a module has anything to show on this Mac.
    func isAvailable(_ module: MenuBarModule) -> Bool {
        switch module {
        case .battery: return snapshot.battery != nil
        case .gpu: return snapshot.gpuUsage != nil
        default: return true
        }
    }
}

extension MenuBarData {
    /// A cheap fingerprint of what a module would display; when it hasn't changed, redrawing is skipped.
    func signature(for module: MenuBarModule, config: MenuBarConfig) -> String {
        let s = snapshot
        let style = config.gaugeStyle(for: module)
        func pct(_ v: Double) -> Int { Int((v * 100).rounded()) }
        func graph(_ history: [Double]) -> String {
            style.showsGraph ? history.suffix(30).map { String(pct($0)) }.joined(separator: ",") : ""
        }
        switch module {
        case .cpu:
            return "c\(pct(s.cpuUsage))|\(graph(cpuHistory))"
        case .gpu:
            return "g\(pct(s.gpuUsage ?? 0))|\(graph(gpuHistory))"
        case .memory:
            return "m\(pct(s.memoryUsage))|\(StatFormat.compactGB(s.memoryUsed))|\(graph(memoryHistory))"
        case .disk:
            return "d\(pct(s.diskUsage))|\(StatFormat.compactGB(UInt64(max(0, s.diskUsed))))"
        case .network:
            let rate: (Double) -> String = config.networkBits ? StatFormat.compactBitRate : StatFormat.compactRate
            return "n\(rate(s.networkIn))|\(rate(s.networkOut))"
        case .battery:
            guard let b = s.battery else { return "b-" }
            return "b\(pct(b.level))|\(b.isCharging)|\(b.onAC)|\(b.minutesRemaining ?? -1)"
        }
    }
}

/// The colors of colorful mode.
enum MenuBarColors {
    static let good = Color(nsColor: .systemGreen)
    static let warning = Color(nsColor: .systemOrange)
    static let critical = Color(nsColor: .systemRed)
    /// Not green, orange or red, because those show a level.
    static let download = Color(nsColor: .systemBlue)
    static let upload = Color(nsColor: .systemPink)
}

/// Colors used when drawing. Monochrome output is rendered as a template image,
/// so it follows the menu bar's appearance automatically.
struct MenuBarPalette {
    var base: Color
    var colored: Bool

    static let template = MenuBarPalette(base: .black, colored: false)
}

/// All visible stats side by side, as they appear in a combined menu bar item.
struct MenuBarStatsView: View {
    let config: MenuBarConfig
    let data: MenuBarData
    var palette: MenuBarPalette = .template

    var body: some View {
        let modules = config.visibleModules.filter(data.isAvailable)
        HStack(spacing: config.spacing) {
            ForEach(Array(modules.enumerated()), id: \.element) { index, module in
                if index > 0 && config.separators {
                    Rectangle().frame(width: 1, height: 14).opacity(0.3)
                }
                MenuBarItemView(module: module, config: config, data: data, palette: palette)
            }
        }
        .foregroundStyle(palette.base)
        .frame(height: 22)
        .fixedSize()
    }

    // MARK: Rendering

    /// An image for a menu bar button, or nil when there is nothing to show.
    @MainActor
    static func renderImage(config: MenuBarConfig, data: MenuBarData) -> NSImage? {
        guard config.visibleModules.contains(where: data.isAvailable) else { return nil }
        let colored = config.colorMode == .colored
        let palette = colored ? MenuBarPalette(base: menuBarIsDark ? .white : .black, colored: true) : .template
        let renderer = ImageRenderer(content: MenuBarStatsView(config: config, data: data, palette: palette))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.nsImage else { return nil }
        image.isTemplate = !colored
        return image
    }

    /// Whether the menu bar is currently drawn dark (needed only for colored output).
    @MainActor
    static var menuBarIsDark: Bool {
        let statusWindow = NSApp.windows.first { NSStringFromClass(type(of: $0)).contains("NSStatusBarWindow") }
        let appearance = statusWindow?.effectiveAppearance ?? NSApp.effectiveAppearance
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

/// One module as drawn in the menu bar.
struct MenuBarItemView: View {
    let module: MenuBarModule
    let config: MenuBarConfig
    let data: MenuBarData
    var palette: MenuBarPalette = .template

    private var s: SystemSnapshot { data.snapshot }
    private var stacked: Bool { config.labelStyle == .stacked }
    private var design: Font.Design { config.roundedFont ? .rounded : .default }

    private var valueFont: Font {
        .system(size: config.fontSize.valueSize(stacked: stacked), weight: config.fontWeight.weight, design: design)
            .monospacedDigit()
    }

    var body: some View {
        Group {
            switch module {
            case .cpu:
                gauge(value: s.cpuUsage, history: data.cpuHistory, valueText: nil)
            case .gpu:
                gauge(value: s.gpuUsage ?? 0, history: data.gpuHistory, valueText: nil)
            case .memory:
                gauge(value: s.memoryUsage, history: data.memoryHistory, valueText: StatFormat.compactGB(s.memoryUsed))
            case .disk:
                gauge(value: s.diskUsage, history: [], valueText: StatFormat.compactGB(UInt64(max(0, s.diskUsed))))
            case .network:
                network
            case .battery:
                if let battery = s.battery { batteryView(battery) }
            }
        }
        .foregroundStyle(palette.base)
    }

    // MARK: Colors

    /// Colorful mode: green when fine, orange past the warning level, red past the critical level.
    private func color(for value: Double) -> Color {
        guard palette.colored else { return palette.base }
        if value >= config.critical(for: module) { return MenuBarColors.critical }
        if value >= config.warning(for: module) { return MenuBarColors.warning }
        return MenuBarColors.good
    }

    private func batteryColor(_ battery: BatteryInfo) -> Color {
        guard palette.colored else { return palette.base }
        if battery.isCharging || battery.onAC { return MenuBarColors.good }
        if battery.level <= config.critical(for: .battery) { return MenuBarColors.critical }
        if battery.level <= config.warning(for: .battery) { return MenuBarColors.warning }
        return MenuBarColors.good
    }

    // MARK: Gauges

    private func gauge(value: Double, history: [Double], valueText: String?) -> some View {
        let style = config.gaugeStyle(for: module)
        let tint = color(for: value)
        let height: CGFloat = stacked ? 9 : 14
        return labeled {
            HStack(spacing: 3) {
                if style.showsBar { VerticalBar(value: value, height: height).foregroundStyle(tint) }
                if style.showsGraph { Sparkline(values: history, height: height).foregroundStyle(tint) }
                if style.showsPercent {
                    Text(StatFormat.percent(value)).font(valueFont).foregroundStyle(tint)
                        .fixedWidth("88%", font: valueFont)
                } else if style == .value, let valueText {
                    Text(valueText).font(valueFont).foregroundStyle(tint)
                        .fixedWidth("99.9G", font: valueFont)
                }
            }
        }
    }

    // MARK: Network

    private var network: some View {
        let rate: (Double) -> String = config.networkBits ? StatFormat.compactBitRate : StatFormat.compactRate
        let up = "↑" + rate(s.networkOut)
        let down = "↓" + rate(s.networkIn)
        let upTint = palette.colored ? MenuBarColors.upload : palette.base
        let downTint = palette.colored ? MenuBarColors.download : palette.base
        let small = Font.system(size: max(8, config.fontSize.valueSize(stacked: true) - 1),
                                weight: config.fontWeight.weight, design: design).monospacedDigit()
        return Group {
            switch config.networkStyle {
            case .both:
                VStack(alignment: .trailing, spacing: -1) {
                    Text(up).font(small).foregroundStyle(upTint)
                    Text(down).font(small).foregroundStyle(downTint)
                }
                .fixedWidth("↑999K", font: small)
            case .download, .upload:
                labeled {
                    Text(config.networkStyle == .download ? down : up)
                        .font(valueFont)
                        .foregroundStyle(config.networkStyle == .download ? downTint : upTint)
                        .fixedWidth("↑999K", font: valueFont)
                }
            }
        }
    }

    // MARK: Battery

    private func batteryView(_ battery: BatteryInfo) -> some View {
        let font = Font.system(size: config.fontSize.valueSize(stacked: false), weight: config.fontWeight.weight, design: design)
            .monospacedDigit()
        let tint = batteryColor(battery)
        return HStack(spacing: 3) {
            if config.batteryShowTime, let minutes = battery.minutesRemaining {
                Text(StatFormat.duration(minutes: minutes)).font(font).opacity(0.8)
            }
            if config.batteryStyle != .icon {
                Text(StatFormat.percent(battery.level)).font(font).foregroundStyle(tint)
            }
            if config.batteryStyle != .percent {
                BatteryGlyph(level: battery.level, charging: battery.isCharging || battery.onAC && battery.level < 1)
                    .foregroundStyle(tint)
            }
        }
    }

    // MARK: Labels

    @ViewBuilder
    private func labeled<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let text = config.label(for: module)
        switch config.labelStyle {
        case .stacked:
            VStack(spacing: 0) {
                Text(text)
                    .font(.system(size: config.fontSize.labelSize, weight: .bold, design: design))
                    .opacity(0.75)
                content()
            }
        case .inline:
            HStack(spacing: 3) {
                Text(text)
                    .font(.system(size: config.fontSize.valueSize(stacked: false) - 2, weight: .semibold, design: design))
                    .opacity(0.75)
                content()
            }
        case .icon:
            HStack(spacing: 3) {
                Image(systemName: module.systemImage)
                    .font(.system(size: config.fontSize.valueSize(stacked: false), weight: .medium))
                content()
            }
        case .none:
            content()
        }
    }
}

// MARK: - Building blocks

private struct VerticalBar: View {
    let value: Double
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 1.5).opacity(0.25)
            RoundedRectangle(cornerRadius: 1.5)
                .frame(height: max(1, height * min(max(value, 0), 1)))
        }
        .frame(width: 4, height: height)
    }
}

struct Sparkline: View {
    let values: [Double]
    let height: CGFloat
    var width: CGFloat = 28
    var samples = 30

    var body: some View {
        Canvas { context, size in
            let points = Array(values.suffix(samples))
            guard points.count > 1 else { return }
            let step = size.width / CGFloat(samples - 1)
            let x0 = size.width - step * CGFloat(points.count - 1)
            var line = Path()
            for (i, v) in points.enumerated() {
                let p = CGPoint(x: x0 + CGFloat(i) * step, y: size.height * (1 - min(max(v, 0), 1)))
                i == 0 ? line.move(to: p) : line.addLine(to: p)
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: x0, y: size.height))
            area.closeSubpath()
            var fill = context
            fill.opacity = 0.35
            fill.fill(area, with: .foreground)
            context.stroke(line, with: .foreground, lineWidth: 1)
        }
        .frame(width: width, height: height)
        .overlay(Rectangle().stroke(lineWidth: 0.5).opacity(0.3))
    }
}

struct BatteryGlyph: View {
    let level: Double
    let charging: Bool

    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5)
                    .stroke(lineWidth: 1)
                    .opacity(0.45)
                RoundedRectangle(cornerRadius: 2)
                    .frame(width: max(2, 19 * min(max(level, 0), 1)), height: 8)
                    .padding(.leading, 2)
            }
            .frame(width: 23, height: 12)
            RoundedRectangle(cornerRadius: 1)
                .frame(width: 1.5, height: 4)
                .opacity(0.45)
        }
        .overlay {
            if charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 9, weight: .black))
                    .offset(x: -1)
                    .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
    }
}

private extension View {
    /// Reserves the width of `sample` so the menu bar doesn't jiggle as numbers change.
    func fixedWidth(_ sample: String, font: Font) -> some View {
        modifier(WidthOf(sample: sample, font: font))
    }
}

private struct WidthOf: ViewModifier {
    let sample: String
    let font: Font

    func body(content: Content) -> some View {
        ZStack(alignment: .trailing) {
            Text(sample).font(font).hidden()
            content
        }
    }
}
