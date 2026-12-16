import AppKit

/// A named set of apps, with where their windows go on each monitor setup.
struct Workspace: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var icon = Self.icons[0]
    var apps: [WorkspaceApp] = []
    var hideOthers = false
    /// One per monitor setup, e.g. the wide monitor at work and the one at home.
    var layouts: [WorkspaceLayout] = []

    static let icons = ["briefcase.fill", "house.fill", "video.fill", "hammer.fill", "paintbrush.fill",
                        "book.fill", "music.note", "gamecontroller.fill", "star.fill", "moon.fill"]
}

struct WorkspaceApp: Codable, Hashable, Identifiable {
    var bundleID: String
    var name: String
    var id: String { bundleID }
}

struct WorkspaceLayout: Codable, Equatable {
    var screens: [ScreenInfo]
    /// Placement by bundle ID. An app without one is opened but not moved.
    var windows: [String: WindowPlacement]

    /// Monitor names for display, e.g. "Built-in Display + LG Wide".
    var title: String { screens.map(\.name).joined(separator: " + ") }
}

/// Where a window sits on a screen, as fractions (0...1) of the area without menu bar and Dock.
/// The origin is at the top left.
struct WindowPlacement: Codable, Equatable {
    var screenID: String
    var x, y, width, height: Double

    init(screenID: String, window: CGRect, area: CGRect) {
        self.screenID = screenID
        let visible = window.intersection(area)
        let rect = visible.isNull ? area : visible
        x = (rect.minX - area.minX) / area.width
        y = (rect.minY - area.minY) / area.height
        width = rect.width / area.width
        height = rect.height / area.height
    }

    func rect(in area: CGRect) -> CGRect {
        let left = (area.minX + x * area.width).rounded(), top = (area.minY + y * area.height).rounded()
        let right = (area.minX + (x + width) * area.width).rounded(), bottom = (area.minY + (y + height) * area.height).rounded()
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

struct ScreenInfo: Codable, Equatable {
    /// Stable across restarts for most monitors.
    var id: String
    var name: String
    /// Both in window coordinates: the origin is the top left of the main screen.
    var frame: CGRect
    /// The frame without menu bar and Dock.
    var area: CGRect

    /// Recognizes a monitor whose ID changed, e.g. after using another port.
    fileprivate var model: String { "\(name)|\(Int(frame.width))x\(Int(frame.height))" }
    fileprivate var size: CGFloat { frame.width * frame.height }

    /// The connected screens. Call on the main thread.
    static func current() -> [ScreenInfo] {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }
        return NSScreen.screens.map { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
            let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
            let id = uuid.flatMap { CFUUIDCreateString(nil, $0) as String? } ?? "display-\(number)"
            return ScreenInfo(id: id, name: screen.localizedName, frame: flip(screen.frame), area: flip(screen.visibleFrame))
        }
    }
}

// MARK: - Matching monitors

extension WorkspaceLayout {
    func isFor(_ current: [ScreenInfo]) -> Bool {
        screens.map(\.id).sorted() == current.map(\.id).sorted()
            || screens.map(\.model).sorted() == current.map(\.model).sorted()
    }

    /// Where each app's window goes on the given screens, scaled if they aren't the saved ones.
    func frames(on current: [ScreenInfo]) -> [String: CGRect] {
        let targets = match(to: current)
        return windows.compactMapValues { placement in
            (targets[placement.screenID] ?? current.first).map { placement.rect(in: $0.area) }
        }
    }

    /// Switches to the given screens, keeping every window's place.
    mutating func adopt(_ current: [ScreenInfo]) {
        let targets = match(to: current)
        for (app, placement) in windows {
            if let screen = targets[placement.screenID] { windows[app]?.screenID = screen.id }
        }
        screens = current
    }

    /// Pairs each saved screen with a connected one: the same monitor if it's there,
    /// otherwise the same model, otherwise the next largest.
    private func match(to current: [ScreenInfo]) -> [String: ScreenInfo] {
        var result: [String: ScreenInfo] = [:]
        var free = current
        func pair(_ saved: ScreenInfo, _ index: Int) { result[saved.id] = free.remove(at: index) }

        for saved in screens {
            if let i = free.firstIndex(where: { $0.id == saved.id }) { pair(saved, i) }
        }
        for saved in screens where result[saved.id] == nil {
            if let i = free.firstIndex(where: { $0.model == saved.model }) { pair(saved, i) }
        }
        for saved in screens.sorted(by: { $0.size > $1.size }) where result[saved.id] == nil {
            if let i = free.indices.max(by: { free[$0].size < free[$1].size }) { pair(saved, i) }
        }
        return result
    }
}

extension Workspace {
    func savedLayout(for screens: [ScreenInfo]) -> WorkspaceLayout? {
        layouts.first { $0.isFor(screens) }
    }

    /// The layout saved for these monitors, or else the most similar one.
    func bestLayout(for screens: [ScreenInfo]) -> WorkspaceLayout? {
        func shape(_ list: [ScreenInfo]) -> CGFloat {
            list.max { $0.size < $1.size }.map { $0.frame.width / max($0.frame.height, 1) } ?? 0
        }
        func difference(_ layout: WorkspaceLayout) -> CGFloat {
            CGFloat(abs(layout.screens.count - screens.count)) * 10 + abs(shape(layout.screens) - shape(screens))
        }
        return savedLayout(for: screens) ?? layouts.min { difference($0) < difference($1) }
    }

    mutating func save(_ layout: WorkspaceLayout) {
        if let index = layouts.firstIndex(where: { $0.isFor(layout.screens) }) {
            layouts[index] = layout
        } else {
            layouts.append(layout)
        }
    }
}
