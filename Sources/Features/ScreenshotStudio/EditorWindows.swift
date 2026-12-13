import AppKit
import SwiftUI

/// Opens and keeps track of screenshot editor windows.
final class EditorWindows {
    private var windows: [NSWindow] = []

    func open(image: CGImage, scale: CGFloat) {
        let document = EditorDocument(image: image, scale: scale)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.initialSize(for: document.size)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Screenshot"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: AnnotationEditorView(document: document) { [weak window] in
            window?.close()
        })
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        windows.append(window)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] note in
            guard let closed = note.object as? NSWindow else { return }
            self?.windows.removeAll { $0 === closed }
        }
    }

    private static func initialSize(for imageSize: CGSize) -> CGSize {
        let visible = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let toolbar: CGFloat = 60
        let maxW = visible.width * 0.8
        let maxH = visible.height * 0.8 - toolbar
        let fit = min(1, maxW / imageSize.width, maxH / imageSize.height)
        return CGSize(width: max(640, imageSize.width * fit + 40), height: max(360, imageSize.height * fit + toolbar + 40))
    }
}
