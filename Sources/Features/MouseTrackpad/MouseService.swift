import AppKit
import IOKit
import IOKit.hid

enum MousePrefs {
    static let reverseVertical = "mouse.reverseVertical"
    static let reverseHorizontal = "mouse.reverseHorizontal"
    static let reverseTrackpad = "mouse.reverseTrackpad"
    static let linearScroll = "mouse.linearScroll"
    static let scrollLines = "mouse.scrollLines"
    static let disableAcceleration = "mouse.disableAcceleration"
    static let pointerSpeed = "mouse.pointerSpeed"
}

/// Mouse tweaks: scroll direction and speed through an event tap (needs Accessibility),
/// pointer acceleration through HID service properties.
final class MouseService: ObservableObject {
    @Published private(set) var tapActive = false
    @Published private(set) var mice: [String] = []

    // Cached settings, read by the event tap callback.
    private struct Settings: Equatable {
        var reverseVertical = true
        var reverseHorizontal = false
        var reverseTrackpad = false
        var linearScroll = false
        var scrollLines = 3
        var disableAcceleration = false
        var pointerSpeed = 0.5
    }

    private var settings = Settings()
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var watchdog: Timer?
    private var defaultsObserver: NSObjectProtocol?
    private var running = false

    private let hidClient = MouseService.makeHIDClient()
    private var pointerModified = false
    private var quitObserver: NSObjectProtocol?
    private var lastServiceIDs: Set<UInt64> = []

    private static let accelerationKey = "HIDMouseAcceleration" as CFString
    private static let linearKey = "HIDUseLinearScalingMouseAcceleration" as CFString

    /// Constant pointer speed (linear scaling) was added in macOS 14.
    static var supportsPointerSpeed: Bool {
        if #available(macOS 14, *) { return true }
        return false
    }

    /// Linear scaling can't be set through the public "simple" client, so use the full one (private API in IOKit).
    private static func makeHIDClient() -> IOHIDEventSystemClient {
        typealias CreateFn = @convention(c) (CFAllocator?) -> Unmanaged<IOHIDEventSystemClient>?
        let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
        if let symbol = dlsym(handle, "IOHIDEventSystemClientCreate"),
           let client = unsafeBitCast(symbol, to: CreateFn.self)(kCFAllocatorDefault)?.takeRetainedValue() {
            return client
        }
        return IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    }

    /// Pointer speed multiplier for a slider position: 0 → 0.25×, 0.5 → 1×, 1 → 4×.
    static func speedMultiplier(_ speed: Double) -> Double {
        pow(4, 2 * speed - 1)
    }

    init() {
        UserDefaults.standard.register(defaults: [
            MousePrefs.reverseVertical: true,
            MousePrefs.reverseHorizontal: false,
            MousePrefs.reverseTrackpad: false,
            MousePrefs.linearScroll: false,
            MousePrefs.scrollLines: 3,
            MousePrefs.disableAcceleration: false,
            MousePrefs.pointerSpeed: 0.5,
        ])
    }

    // MARK: Lifecycle

    func start() {
        guard !running else { return }
        running = true
        reloadSettings()
        installTap()
        applyPointerSettings()

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // This fires for every MacPilot setting; only react to mouse settings.
            guard let self else { return }
            let previous = self.settings
            self.reloadSettings()
            if self.settings != previous { self.applyPointerSettings() }
        }
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.restorePointerSettings() }

        // Retries the tap once permission is granted, and re-applies settings to newly connected mice.
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.watchdogTick() }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    func stop() {
        guard running else { return }
        running = false
        watchdog?.invalidate()
        watchdog = nil
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        quitObserver = nil
        removeTap()
        restorePointerSettings()
    }

    private func reloadSettings() {
        let d = UserDefaults.standard
        settings = Settings(
            reverseVertical: d.bool(forKey: MousePrefs.reverseVertical),
            reverseHorizontal: d.bool(forKey: MousePrefs.reverseHorizontal),
            reverseTrackpad: d.bool(forKey: MousePrefs.reverseTrackpad),
            linearScroll: d.bool(forKey: MousePrefs.linearScroll),
            scrollLines: max(1, d.integer(forKey: MousePrefs.scrollLines)),
            disableAcceleration: d.bool(forKey: MousePrefs.disableAcceleration),
            pointerSpeed: d.double(forKey: MousePrefs.pointerSpeed)
        )
    }

    private func watchdogTick() {
        if tap == nil {
            installTap()
        } else if let tap, !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        let services = mouseServices()
        // macOS resets the speed when its own mouse settings change, so check that ours is still in place.
        let wasReset = settings.disableAcceleration && services.contains {
            (IOHIDServiceClientCopyProperty($0.client, Self.accelerationKey) as? NSNumber)?.intValue != targetAcceleration
        }
        if wasReset || Set(services.map(\.id)) != lastServiceIDs { applyPointerSettings() }
    }

    // MARK: Scroll event tap

    private func installTap() {
        guard tap == nil, AXIsProcessTrusted() else {
            tapActive = tap != nil
            return
        }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let service = Unmanaged<MouseService>.fromOpaque(userInfo).takeUnretainedValue()
            return service.handle(type: type, event: event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            tapActive = false
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        tapSource = source
        tapActive = true
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        tapActive = false
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type == .scrollWheel else { return Unmanaged.passUnretained(event) }

        let s = settings
        // Trackpads and Magic Mouse send continuous (pixel) scrolling; wheel mice send line steps.
        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        if continuous {
            if s.reverseTrackpad {
                Self.negate(event, axis: 1)
                Self.negate(event, axis: 2)
            }
            return Unmanaged.passUnretained(event)
        }

        if s.linearScroll {
            Self.makeLinear(event, axis: 1, lines: s.scrollLines)
            Self.makeLinear(event, axis: 2, lines: s.scrollLines)
        }
        if s.reverseVertical { Self.negate(event, axis: 1) }
        if s.reverseHorizontal { Self.negate(event, axis: 2) }
        return Unmanaged.passUnretained(event)
    }

    private static func fields(axis: Int) -> (delta: CGEventField, fixed: CGEventField, point: CGEventField) {
        axis == 1
            ? (.scrollWheelEventDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventPointDeltaAxis1)
            : (.scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis2)
    }

    private static func negate(_ event: CGEvent, axis: Int) {
        let f = fields(axis: axis)
        event.setIntegerValueField(f.delta, value: -event.getIntegerValueField(f.delta))
        event.setDoubleValueField(f.fixed, value: -event.getDoubleValueField(f.fixed))
        event.setIntegerValueField(f.point, value: -event.getIntegerValueField(f.point))
    }

    /// Replaces accelerated wheel deltas with a fixed number of lines per notch.
    private static func makeLinear(_ event: CGEvent, axis: Int, lines: Int) {
        let f = fields(axis: axis)
        let raw = event.getDoubleValueField(f.fixed)
        guard raw != 0 else { return }
        let sign: Int64 = raw > 0 ? 1 : -1
        let n = Int64(lines)
        event.setIntegerValueField(f.delta, value: sign * n)
        event.setDoubleValueField(f.fixed, value: Double(sign * n))
        event.setIntegerValueField(f.point, value: sign * n * 10)
    }

    // MARK: Pointer acceleration

    private struct MouseServiceRef {
        let id: UInt64
        let name: String
        let client: IOHIDServiceClient
    }

    private func mouseServices() -> [MouseServiceRef] {
        guard let services = IOHIDEventSystemClientCopyServices(hidClient) as? [IOHIDServiceClient] else { return [] }
        return services.compactMap { service in
            guard IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Mouse)) != 0 else { return nil }
            let name = IOHIDServiceClientCopyProperty(service, kIOHIDProductKey as CFString) as? String ?? "Mouse"
            // Leave trackpads to the system's own trackpad settings.
            guard !name.localizedCaseInsensitiveContains("trackpad") else { return nil }
            let id = (IOHIDServiceClientGetRegistryID(service) as? NSNumber)?.uint64Value ?? 0
            return MouseServiceRef(id: id, name: name, client: service)
        }
    }

    private func applyPointerSettings() {
        let services = mouseServices()
        lastServiceIDs = Set(services.map(\.id))
        mice = Array(Set(services.map(\.name))).sorted()

        guard running, settings.disableAcceleration else {
            restorePointerSettings()
            return
        }

        pointerModified = true
        for service in services {
            if Self.supportsPointerSpeed {
                IOHIDServiceClientSetProperty(service.client, Self.linearKey, NSNumber(value: 1))
            }
            IOHIDServiceClientSetProperty(service.client, Self.accelerationKey, NSNumber(value: targetAcceleration))
        }
    }

    /// With linear scaling this is a constant speed multiplier (16.16 fixed point).
    /// Before macOS 14, a negative value turns acceleration off, at a fixed speed.
    private var targetAcceleration: Int {
        Self.supportsPointerSpeed ? Int(Self.speedMultiplier(settings.pointerSpeed) * 65536) : -65536
    }

    /// Back to the speed and acceleration chosen in System Settings.
    private func restorePointerSettings() {
        guard pointerModified else { return }
        pointerModified = false
        let global = UserDefaults.standard
        // 0.6875 is the macOS default when the user never changed the tracking speed.
        let scaling = (global.object(forKey: "com.apple.mouse.scaling") as? NSNumber)?.doubleValue ?? 0.6875
        let linear = global.bool(forKey: "com.apple.mouse.linear")
        for service in mouseServices() {
            if Self.supportsPointerSpeed {
                IOHIDServiceClientSetProperty(service.client, Self.linearKey, NSNumber(value: linear ? 1 : 0))
            }
            IOHIDServiceClientSetProperty(service.client, Self.accelerationKey, NSNumber(value: Int(scaling * 65536)))
        }
    }

    static var hasAccessibility: Bool { AXIsProcessTrusted() }
}
