import AppKit
import CoreGraphics

enum ScreenshotPrefs {
    static let openEditor = "screenshots.openEditor"
    static let saveToDisk = "screenshots.saveToDisk"
    static let saveFolder = "screenshots.saveFolder"
    static let playSound = "screenshots.playSound"

    static var defaultFolder: String {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path ?? NSHomeDirectory()
    }
}

/// Captures screenshots with the system `screencapture` tool, copies them to the
/// clipboard, optionally saves them, and opens the editor.
final class ScreenshotService: ObservableObject {
    enum Mode {
        case area, window, fullScreen
    }

    @Published private(set) var lastError: String?

    private let editors = EditorWindows()
    private var isCapturing = false
    private let defaults = UserDefaults.standard

    init() {
        defaults.register(defaults: [
            ScreenshotPrefs.openEditor: true,
            ScreenshotPrefs.saveToDisk: false,
            ScreenshotPrefs.saveFolder: ScreenshotPrefs.defaultFolder,
            ScreenshotPrefs.playSound: true,
        ])
    }

    func start() {
        let shortcuts = ShortcutCenter.shared
        shortcuts.setHandler(.captureArea) { [weak self] in self?.capture(.area) }
        shortcuts.setHandler(.captureWindow) { [weak self] in self?.capture(.window) }
        shortcuts.setHandler(.captureFullScreen) { [weak self] in self?.capture(.fullScreen) }
    }

    func stop() {
        let shortcuts = ShortcutCenter.shared
        shortcuts.setHandler(.captureArea, nil)
        shortcuts.setHandler(.captureWindow, nil)
        shortcuts.setHandler(.captureFullScreen, nil)
    }

    static var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecordingPermission() {
        if !CGRequestScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func capture(_ mode: Mode) {
        guard !isCapturing else { return }
        isCapturing = true

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacPilot-\(UUID().uuidString).png")
        var args: [String] = []
        if !defaults.bool(forKey: ScreenshotPrefs.playSound) { args.append("-x") }
        switch mode {
        case .area: args.append("-i")
        case .window: args += ["-i", "-W"]
        case .fullScreen: args.append("-m")
        }
        args.append(tmp.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = args
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.finishCapture(at: tmp) }
        }
        do {
            try process.run()
        } catch {
            isCapturing = false
            lastError = "Could not start screencapture: \(error.localizedDescription)"
        }
    }

    private func finishCapture(at url: URL) {
        isCapturing = false
        // No file means the user cancelled with Escape.
        guard FileManager.default.fileExists(atPath: url.path),
              // Loaded into memory, because the file may be gone before the image is decoded.
              let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }

        let scale = NSScreen.main?.backingScaleFactor ?? 2
        Self.copyToClipboard(image, scale: scale)
        lastError = nil

        if defaults.bool(forKey: ScreenshotPrefs.saveToDisk) {
            saveToFolder(url)
        } else {
            try? FileManager.default.removeItem(at: url)
        }

        if defaults.bool(forKey: ScreenshotPrefs.openEditor) {
            editors.open(image: image, scale: scale)
        }
    }

    private func saveToFolder(_ url: URL) {
        let folder = URL(fileURLWithPath: defaults.string(forKey: ScreenshotPrefs.saveFolder) ?? ScreenshotPrefs.defaultFolder)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let destination = folder.appendingPathComponent("Screenshot \(formatter.string(from: Date())).png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: destination)
        } catch {
            lastError = "Could not save screenshot: \(error.localizedDescription)"
        }
    }

    private static let encodingQueue = DispatchQueue(label: "MacPilot.screenshots", qos: .userInitiated)

    /// Encodes in the background, then copies. `completion` runs on the main thread once the image is on the clipboard.
    static func copyToClipboard(_ image: CGImage, scale: CGFloat, completion: (() -> Void)? = nil) {
        encodingQueue.async {
            let rep = NSBitmapImageRep(cgImage: image)
            rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
            guard let png = rep.representation(using: .png, properties: [:]) else { return }
            let tiff = rep.tiffRepresentation
            DispatchQueue.main.async {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setData(png, forType: .png)
                if let tiff { pasteboard.setData(tiff, forType: .tiff) }
                completion?()
            }
        }
    }
}
