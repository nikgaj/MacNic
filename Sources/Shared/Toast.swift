import AppKit

/// A short message near the bottom of the screen. It never takes clicks or focus.
final class Toast {
    private var panel: NSPanel?
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var hideTimer: Timer?

    private static let height: CGFloat = 36

    /// Says only what kind of thing was copied, not its content.
    func show(for item: ClipItem) {
        switch item.kind {
        case .text: show("Text copied")
        case .image: show("Image copied")
        case .files:
            let count = item.fileURLs?.count ?? 1
            show(count == 1 ? "File copied" : "\(count) files copied")
        }
    }

    func hide() {
        hideTimer?.invalidate()
        hideTimer = nil
        panel?.orderOut(nil)
    }

    func show(_ message: String, symbol: String = "checkmark.circle.fill", color: NSColor = .systemGreen,
              duration: TimeInterval = 1.2) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        label.stringValue = message
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.contentTintColor = color

        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let width = (label.intrinsicContentSize.width + 54).rounded(.up)
        panel.setFrame(NSRect(x: (screen.visibleFrame.midX - width / 2).rounded(), y: screen.visibleFrame.minY + 32,
                              width: width, height: Self.height), display: true)

        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        fade(to: 1, duration: 0.12)

        hideTimer?.invalidate()
        let timer = Timer(timeInterval: duration, repeats: false) { [weak self] _ in self?.fadeOut() }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    private func fadeOut() {
        hideTimer = nil
        fade(to: 0, duration: 0.25) { [weak self] in
            // Another copy may have brought it back in the meantime.
            if let self, self.hideTimer == nil { self.panel?.orderOut(nil) }
        }
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval, completion: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            panel?.animator().alphaValue = alpha
        }, completionHandler: completion)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 140, height: Self.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.maskImage = Self.capsuleMask

        label.font = .systemFont(ofSize: 13, weight: .medium)

        let stack = NSStackView(views: [icon, label])
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: background.centerYAnchor),
        ])
        panel.contentView = background
        return panel
    }

    private static let capsuleMask: NSImage = {
        let radius = height / 2
        let image = NSImage(size: NSSize(width: height + 1, height: height), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: 0, left: radius, bottom: 0, right: radius)
        image.resizingMode = .stretch
        return image
    }()
}
