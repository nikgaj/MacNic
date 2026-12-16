import AppKit
import CoreGraphics

struct DisplayModeOption: Identifiable, Hashable {
    let id: Int32
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let refreshRate: Double

    var isHiDPI: Bool { pixelWidth > width }

    /// Modes that look the same apart from refresh rate share this key.
    var resolutionKey: String { "\(width)x\(height)x\(isHiDPI)" }

    var resolutionLabel: String {
        "\(width) × \(height)" + (isHiDPI ? "  HiDPI" : "")
    }

    var refreshLabel: String {
        refreshRate > 0 ? "\(Int(refreshRate.rounded())) Hz" : "Default"
    }
}

struct DisplayInfo: Identifiable {
    enum BrightnessMethod {
        case builtIn, ddc, software

        var label: String {
            switch self {
            case .builtIn: return "Built-in"
            case .ddc: return "Hardware (DDC)"
            case .software: return "Software dimming"
            }
        }
    }

    let id: CGDirectDisplayID
    var name: String
    var isBuiltIn: Bool
    var isMain: Bool
    var modes: [DisplayModeOption]
    var currentMode: DisplayModeOption?
    var brightnessMethod: BrightnessMethod

    /// One entry per resolution, using the current refresh rate where possible.
    var resolutions: [DisplayModeOption] {
        var byKey: [String: DisplayModeOption] = [:]
        for mode in modes {
            if let existing = byKey[mode.resolutionKey] {
                let wantsCurrent = abs(mode.refreshRate - (currentMode?.refreshRate ?? 0)) < 0.5
                let hasCurrent = abs(existing.refreshRate - (currentMode?.refreshRate ?? 0)) < 0.5
                if wantsCurrent && !hasCurrent { byKey[mode.resolutionKey] = mode }
            } else {
                byKey[mode.resolutionKey] = mode
            }
        }
        return byKey.values.sorted {
            ($0.width, $0.height, $0.isHiDPI ? 1 : 0) > ($1.width, $1.height, $1.isHiDPI ? 1 : 0)
        }
    }

    /// One mode per size, preferring the sharper HiDPI version, smallest first.
    var sizes: [DisplayModeOption] {
        var bySize: [String: DisplayModeOption] = [:]
        for mode in resolutions {
            let key = "\(mode.width)x\(mode.height)"
            if let existing = bySize[key], existing.isHiDPI || !mode.isHiDPI { continue }
            bySize[key] = mode
        }
        return bySize.values.sorted { ($0.width, $0.height) < ($1.width, $1.height) }
    }

    /// Sizes with the screen's own shape, from smallest to largest text.
    var textSizes: [DisplayModeOption] {
        guard let native = sizes.last, native.height > 0 else { return [] }
        let shape = Double(native.width) / Double(native.height)
        return sizes.reversed().filter { mode in
            let isCurrent = mode.width == currentMode?.width && mode.height == currentMode?.height
            return isCurrent || abs(Double(mode.width) / Double(max(mode.height, 1)) - shape) < 0.03
        }
    }

    /// Refresh rates available at the current resolution.
    var refreshOptions: [DisplayModeOption] {
        guard let currentMode else { return [] }
        var seen = Set<Int>()
        return modes
            .filter { $0.resolutionKey == currentMode.resolutionKey }
            .sorted { $0.refreshRate > $1.refreshRate }
            .filter { seen.insert(Int($0.refreshRate.rounded())).inserted }
    }
}

/// Lists displays and controls their resolution and brightness.
final class DisplayService: ObservableObject {
    @Published private(set) var displays: [DisplayInfo] = []
    /// 0...1 per display.
    @Published private(set) var brightness: [CGDirectDisplayID: Double] = [:]

    private var cgModes: [CGDirectDisplayID: [Int32: CGDisplayMode]] = [:]
    private var ddcServices: [CGDirectDisplayID: CFTypeRef] = [:]
    private var ddcMax: [CGDirectDisplayID: UInt16] = [:]
    private var pendingDDC: [CGDirectDisplayID: Double] = [:]
    private var ddcWriting: Set<CGDirectDisplayID> = []
    /// Displays whose DDC read failed; they use software dimming until MacNic restarts.
    private var ddcFailed: Set<CGDirectDisplayID> = []
    private let ddcQueue = DispatchQueue(label: "MacNic.ddc")
    private var running = false
    private var refreshScheduled = false

    func start() {
        guard !running else { return }
        running = true
        CGDisplayRegisterReconfigurationCallback(Self.reconfigured, Unmanaged.passUnretained(self).toOpaque())
        refresh()
    }

    func stop() {
        guard running else { return }
        running = false
        CGDisplayRemoveReconfigurationCallback(Self.reconfigured, Unmanaged.passUnretained(self).toOpaque())
        SoftwareDimming.resetAll()
        brightness = brightness.filter { id, _ in displays.first { $0.id == id }?.brightnessMethod != .software }
    }

    private static let reconfigured: CGDisplayReconfigurationCallBack = { _, flags, userInfo in
        guard let userInfo, !flags.contains(.beginConfigurationFlag) else { return }
        let service = Unmanaged<DisplayService>.fromOpaque(userInfo).takeUnretainedValue()
        DispatchQueue.main.async { service.scheduleRefresh() }
    }

    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshScheduled = false
            if self?.running == true { self?.refresh() }
        }
    }

    // MARK: Discovery

    func refresh() {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)

        let externalIDs = ids.filter { CGDisplayIsBuiltin($0) == 0 }.sorted()
        let services = ArmDDC.externalServices()
        var ddc: [CGDirectDisplayID: CFTypeRef] = [:]
        // Match services to displays only when the mapping is unambiguous.
        if services.count == externalIDs.count {
            for (id, service) in zip(externalIDs, services) { ddc[id] = service }
        }
        ddcServices = ddc

        var result: [DisplayInfo] = []
        var modeCache: [CGDirectDisplayID: [Int32: CGDisplayMode]] = [:]
        for id in ids {
            let isBuiltIn = CGDisplayIsBuiltin(id) != 0
            let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
            let all = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? [])
                .filter { $0.isUsableForDesktopGUI() }
            var cache: [Int32: CGDisplayMode] = [:]
            var modes: [DisplayModeOption] = []
            var seen = Set<String>()
            for mode in all {
                let option = Self.option(for: mode)
                let key = "\(option.resolutionKey)@\(Int(option.refreshRate.rounded()))"
                guard seen.insert(key).inserted else { continue }
                cache[option.id] = mode
                modes.append(option)
            }
            modeCache[id] = cache

            let method: DisplayInfo.BrightnessMethod
            if isBuiltIn, BuiltInBrightness.get(id) != nil {
                method = .builtIn
            } else if ddc[id] != nil, !ddcFailed.contains(id) {
                method = .ddc
            } else {
                method = .software
            }

            result.append(DisplayInfo(
                id: id,
                name: Self.name(for: id, isBuiltIn: isBuiltIn),
                isBuiltIn: isBuiltIn,
                isMain: CGDisplayIsMain(id) != 0,
                modes: modes,
                currentMode: CGDisplayCopyDisplayMode(id).map(Self.option(for:)),
                brightnessMethod: method
            ))
        }
        cgModes = modeCache
        displays = result.sorted { ($0.isMain ? 0 : 1, $0.id) < ($1.isMain ? 0 : 1, $1.id) }
        loadBrightness()
    }

    private static func option(for mode: CGDisplayMode) -> DisplayModeOption {
        DisplayModeOption(id: mode.ioDisplayModeID, width: mode.width, height: mode.height,
                          pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight, refreshRate: mode.refreshRate)
    }

    private static func name(for id: CGDirectDisplayID, isBuiltIn: Bool) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let screen = NSScreen.screens.first(where: { ($0.deviceDescription[key] as? NSNumber)?.uint32Value == id }) {
            return screen.localizedName
        }
        return isBuiltIn ? "Built-in Display" : "Display \(id)"
    }

    private func loadBrightness() {
        for display in displays where brightness[display.id] == nil {
            switch display.brightnessMethod {
            case .builtIn:
                brightness[display.id] = BuiltInBrightness.get(display.id) ?? 1
            case .software:
                brightness[display.id] = 1
            case .ddc:
                guard let service = ddcServices[display.id] else { continue }
                let id = display.id
                ddcQueue.async { [weak self] in
                    let reading = ArmDDC.read(service, command: ArmDDC.brightness)
                    DispatchQueue.main.async {
                        guard let self else { return }
                        if let reading {
                            self.ddcMax[id] = reading.max
                            self.brightness[id] = Double(reading.current) / Double(reading.max)
                        } else {
                            // Monitor did not answer (DDC/CI off, dock or hub in between): fall back.
                            self.ddcFailed.insert(id)
                            if let index = self.displays.firstIndex(where: { $0.id == id }) {
                                self.displays[index].brightnessMethod = .software
                            }
                            self.brightness[id] = 1
                        }
                    }
                }
            }
        }
    }

    // MARK: Control

    /// Each display back to its default resolution, and software dimming removed.
    func resetToDefaults() {
        SoftwareDimming.resetAll()
        if !running { refresh() }
        for display in displays {
            if display.brightnessMethod == .software { brightness[display.id] = 1 }
            let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
            let modes = CGDisplayCopyAllDisplayModes(display.id, options) as? [CGDisplayMode] ?? []
            // kDisplayModeDefaultFlag: the mode macOS picks for this display by default.
            guard let mode = modes.first(where: { $0.ioFlags & 0x4 != 0 && $0.isUsableForDesktopGUI() }),
                  mode.ioDisplayModeID != display.currentMode?.id else { continue }
            var config: CGDisplayConfigRef?
            guard CGBeginDisplayConfiguration(&config) == .success else { continue }
            CGConfigureDisplayWithDisplayMode(config, display.id, mode, nil)
            if CGCompleteDisplayConfiguration(config, .permanently) != .success {
                CGCancelDisplayConfiguration(config)
            }
        }
        refresh()
    }

    /// The refresh rate the user wants per display, and the mode we last switched to.
    /// Some sizes don't offer that rate, so it's remembered for when the size changes back.
    private var wantedRate: [CGDirectDisplayID: (rate: Double, lastMode: Int32)] = [:]

    private func keepingRate(_ mode: DisplayModeOption, for id: CGDirectDisplayID) -> DisplayModeOption {
        guard let display = displays.first(where: { $0.id == id }), let current = display.currentMode else { return mode }
        let chosen = Self.mode(mode, in: display.modes, current: current, wanted: wantedRate[id])
        wantedRate[id] = (chosen.rate, chosen.mode.id)
        return chosen.mode
    }

    static func mode(_ mode: DisplayModeOption, in modes: [DisplayModeOption], current: DisplayModeOption,
                     wanted: (rate: Double, lastMode: Int32)?) -> (mode: DisplayModeOption, rate: Double) {
        // Same size: the user is picking a rate.
        if mode.resolutionKey == current.resolutionKey { return (mode, mode.refreshRate) }
        // If it was changed elsewhere since, that choice counts instead.
        let rate = wanted.flatMap { $0.lastMode == current.id ? $0.rate : nil } ?? current.refreshRate
        let best = modes.filter { $0.resolutionKey == mode.resolutionKey }
            .min { abs($0.refreshRate - rate) < abs($1.refreshRate - rate) }
        return (best ?? mode, rate)
    }

    func setMode(_ mode: DisplayModeOption, for display: CGDirectDisplayID) {
        let mode = keepingRate(mode, for: display)
        guard let cgMode = cgModes[display]?[mode.id] else { return }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return }
        CGConfigureDisplayWithDisplayMode(config, display, cgMode, nil)
        if CGCompleteDisplayConfiguration(config, .permanently) != .success {
            CGCancelDisplayConfiguration(config)
        }
        refresh()
    }

    func setBrightness(_ value: Double, for display: CGDirectDisplayID) {
        let value = max(0, min(1, value))
        brightness[display] = value
        guard let info = displays.first(where: { $0.id == display }) else { return }
        switch info.brightnessMethod {
        case .builtIn:
            BuiltInBrightness.set(display, value)
        case .software:
            SoftwareDimming.set(display, value)
        case .ddc:
            queueDDC(value, for: display)
        }
    }

    /// DDC writes are slow; keep only the latest slider value per display.
    private func queueDDC(_ value: Double, for display: CGDirectDisplayID) {
        pendingDDC[display] = value
        guard !ddcWriting.contains(display), let service = ddcServices[display] else { return }
        ddcWriting.insert(display)
        drainDDC(display, service: service)
    }

    private func drainDDC(_ display: CGDirectDisplayID, service: CFTypeRef) {
        guard let value = pendingDDC.removeValue(forKey: display) else {
            ddcWriting.remove(display)
            return
        }
        let maxValue = Double(ddcMax[display] ?? 100)
        ddcQueue.async { [weak self] in
            ArmDDC.write(service, command: ArmDDC.brightness, value: UInt16((value * maxValue).rounded()))
            DispatchQueue.main.async { self?.drainDDC(display, service: service) }
        }
    }
}
