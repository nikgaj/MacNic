import AppKit
import CoreGraphics

enum ScreenshotPrefs {
    static let openEditor = "screenshots.openEditor"
    static let saveToDisk = "screenshots.saveToDisk"
    static let saveFolder = "screenshots.saveFolder"
    static let playSound = "screenshots.playSound"
    static let colorFormat = "screenshots.colorFormat"

    static var defaultFolder: String {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path ?? NSHomeDirectory()
    }
}

/// Captures screenshots with the system `screencapture` tool, copies them to the
/// clipboard, optionally saves them, and opens the editor.
final class ScreenshotService: ObservableObject {
    enum Mode {
        case area, window, fullScreen
        /// Select an area and copy the text in it instead of the picture.
        case text
    }

    @Published private(set) var lastError: String?

    private let editors = EditorWindows()
    private let toast = Toast()
    private var colorSampler: NSColorSampler?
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
        shortcuts.setHandler(.captureText) { [weak self] in self?.capture(.text) }
        shortcuts.setHandler(.pickColor) { [weak self] in self?.pickColor() }
    }

    func stop() {
        let shortcuts = ShortcutCenter.shared
        shortcuts.setHandler(.captureArea, nil)
        shortcuts.setHandler(.captureWindow, nil)
        shortcuts.setHandler(.captureFullScreen, nil)
        shortcuts.setHandler(.captureText, nil)
        shortcuts.setHandler(.pickColor, nil)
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
            .appendingPathComponent("MacNic-\(UUID().uuidString).png")
        var args: [String] = []
        if mode == .text || !defaults.bool(forKey: ScreenshotPrefs.playSound) { args.append("-x") }
        switch mode {
        case .area, .text: args.append("-i")
        case .window: args += ["-i", "-W"]
        case .fullScreen: args.append("-m")
        }
        args.append(tmp.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = args
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.finishCapture(at: tmp, mode: mode) }
        }
        do {
            try process.run()
        } catch {
            isCapturing = false
            lastError = "Could not start screencapture: \(error.localizedDescription)"
        }
    }

    private func finishCapture(at url: URL, mode: Mode) {
        isCapturing = false
        // No file means the user cancelled with Escape.
        guard FileManager.default.fileExists(atPath: url.path),
              // Loaded into memory, because the file may be gone before the image is decoded.
              let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }

        if mode == .text {
            try? FileManager.default.removeItem(at: url)
            copyText(in: image)
            return
        }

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

    private func copyText(in image: CGImage) {
        TextRecognizer.recognize(image) { [weak self] text in
            guard !text.isEmpty else {
                self?.toast.show("No text found", symbol: "text.viewfinder", color: .systemOrange, duration: 2)
                return
            }
            Self.copy(text)
            self?.toast.show("Text copied")
        }
    }

    /// Shows macOS's magnifier and copies the color that's clicked. Needs no permission.
    func pickColor() {
        guard colorSampler == nil else { return }
        let sampler = NSColorSampler()
        colorSampler = sampler
        sampler.show { [weak self] color in
            guard let self else { return }
            self.colorSampler = nil
            let format = ColorFormat(rawValue: self.defaults.string(forKey: ScreenshotPrefs.colorFormat) ?? "") ?? .hex
            guard let color, let code = format.string(for: color) else { return }
            Self.copy(code)
            self.toast.show("\(code) copied", symbol: "circle.fill", color: color, duration: 2)
        }
    }

    private static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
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

    private static let encodingQueue = DispatchQueue(label: "MacNic.screenshots", qos: .userInitiated)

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
