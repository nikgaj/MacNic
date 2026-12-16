import AppKit
import Combine
import SwiftUI

/// Sizes of the player on the current screen.
final class NotchLayout: ObservableObject {
    @Published var expanded = false
    /// Width of the camera notch, or 0 on screens without one.
    @Published var notchWidth: CGFloat = 0
    @Published var barHeight: CGFloat = 24

    var hasNotch: Bool { notchWidth > 0 }
    var compactSize: CGSize {
        CGSize(width: hasNotch ? notchWidth + 2 * (barHeight + 8) : 210, height: barHeight)
    }
    var expandedSize: CGSize {
        CGSize(width: max(360, notchWidth + 120), height: topInset + 142)
    }
    /// Space the notch takes up at the top of the open player.
    var topInset: CGFloat { hasNotch ? barHeight : 10 }
}

/// Reports the pointer entering and leaving, even while another app is active.
private final class HoverHostingView<Content: View>: NSHostingView<Content> {
    var onHover: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["notch"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: ["notch": true]))
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if event.trackingArea?.userInfo?["notch"] != nil { onHover?(true) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if event.trackingArea?.userInfo?["notch"] != nil { onHover?(false) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Keeps the player at its full size, centered at the top, whatever the window's size is.
/// Resizing the window then only reveals more of it and never moves its content sideways.
private final class CenteredContainer: NSView {
    private let content: NSView
    var contentSize: CGSize { didSet { if contentSize != oldValue { needsLayout = true } } }

    init(content: NSView, size: CGSize) {
        self.content = content
        contentSize = size
        super.init(frame: .zero)
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeContent()
    }

    override func layout() {
        super.layout()
        placeContent()
    }

    private func placeContent() {
        let frame = NSRect(x: (bounds.width - contentSize.width) / 2, y: bounds.height - contentSize.height,
                           width: contentSize.width, height: contentSize.height)
        if content.frame != frame { content.frame = frame }
    }
}

/// Owns the window around the notch (or the pill at the top of screens without one).
final class NotchPanelController {
    private unowned let service: NowPlayingService
    private let layout = NotchLayout()
    private var panel: NSPanel?
    private var cancellables = Set<AnyCancellable>()
    private var hoverWork: DispatchWorkItem?
    private static let animation = Animation.spring(response: 0.35, dampingFraction: 0.82)

    init(service: NowPlayingService) {
        self.service = service
    }

    func start() {
        service.$track.map { $0 != nil }.removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .merge(with: NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
            .store(in: &cancellables)
    }

    func stop() {
        cancellables.removeAll()
        hoverWork?.cancel()
        layout.expanded = false
        panel?.orderOut(nil)
        panel = nil
    }

    /// The screen with a notch if there is one, otherwise the one with the menu bar.
    private var targetScreen: NSScreen? {
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) { return notched }
        return UserDefaults.standard.bool(forKey: NowPlayingPrefs.showWithoutNotch) ? NSScreen.screens.first : nil
    }

    private func update() {
        guard service.track != nil, let screen = targetScreen else {
            hoverWork?.cancel()
            layout.expanded = false
            panel?.orderOut(nil)
            return
        }
        var notch: CGFloat = 0
        var height = screen.frame.maxY - screen.visibleFrame.maxY
        if screen.safeAreaInsets.top > 0 {
            height = screen.safeAreaInsets.top
            if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
                notch = screen.frame.width - left.width - right.width
            }
        }
        // With an auto-hiding menu bar there is no height to measure.
        if height < 20 { height = 24 }
        if layout.notchWidth != notch { layout.notchWidth = notch }
        if layout.barHeight != height { layout.barHeight = height }

        let panel = self.panel ?? makePanel()
        self.panel = panel
        (panel.contentView as? CenteredContainer)?.contentSize = layout.expandedSize
        place(panel, on: screen)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func place(_ panel: NSPanel, on screen: NSScreen) {
        let size = layout.expanded ? layout.expandedSize : layout.compactSize
        let frame = NSRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Above the menu bar. Left out of other apps' full-screen spaces, so it never covers a video.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let view = HoverHostingView(rootView: NotchPlayerView(service: service, layout: layout))
        view.sizingOptions = []
        view.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        // As the window's own content view, SwiftUI would resize the window during animations and
        // fight with `expand()`, which ends in an endless layout loop. Inside a container it can't.
        panel.contentView = CenteredContainer(content: view, size: layout.expandedSize)
        return panel
    }

    // MARK: Expanding

    private func hoverChanged(_ inside: Bool) {
        hoverWork?.cancel()
        let work = DispatchWorkItem { [weak self] in inside ? self?.expand() : self?.collapse() }
        hoverWork = work
        // Short delays, so brushing past doesn't open or close it.
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.12 : 0.3), execute: work)
    }

    private func expand() {
        guard !layout.expanded, service.track != nil, let panel, let screen = targetScreen else { return }
        service.refresh()
        // Grow the window first, then animate the content inside it.
        let size = layout.expandedSize
        panel.setFrame(NSRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
        withAnimation(Self.animation) { layout.expanded = true }
    }

    private func collapse() {
        guard layout.expanded, let panel else { return }
        // Resizing can report an exit while the pointer is still inside, and a drag may leave the window.
        if panel.frame.contains(NSEvent.mouseLocation) || NSEvent.pressedMouseButtons != 0 {
            hoverChanged(false)
            return
        }
        withAnimation(Self.animation) { layout.expanded = false }
        // Shrink the window once the animation is done, so it doesn't block clicks underneath.
        let work = DispatchWorkItem { [weak self] in self?.update() }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}
