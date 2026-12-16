import AppKit
import SwiftUI

enum NowPlayingPrefs {
    /// Show a small pill at the top of screens that have no notch.
    static let showWithoutNotch = "nowPlaying.showWithoutNotch"
    /// Keep the bars moving while the player is closed.
    static let alwaysAnimate = "nowPlaying.alwaysAnimate"
}

/// Music apps MacPilot can follow. (macOS doesn't let apps read what other players are playing.)
enum MusicPlayer: String, CaseIterable {
    case spotify = "com.spotify.client"
    case music = "com.apple.Music"

    var name: String { self == .spotify ? "Spotify" : "Music" }

    /// Broadcast by the player whenever the track or play state changes.
    var notification: Notification.Name {
        Notification.Name(self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo")
    }

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
}

struct NowPlayingTrack: Equatable {
    var player: MusicPlayer
    var title: String
    var artist: String
    var album: String
    /// Seconds.
    var duration: Double
    var isPlaying: Bool
    /// Playback position at `positionDate`.
    var position: Double
    var positionDate = Date()

    /// Identifies the song, whatever its play state.
    var key: String { [player.rawValue, title, artist, album].joined(separator: "\u{1F}") }

    func position(at date: Date) -> Double {
        let current = isPlaying ? position + date.timeIntervalSince(positionDate) : position
        return min(max(0, current), max(duration, 0))
    }
}

/// Follows Spotify and Apple Music. Updates arrive as notifications, so nothing is polled;
/// artwork and controls go through AppleScript, which needs the user's permission.
final class NowPlayingService: ObservableObject {
    @Published private(set) var track: NowPlayingTrack?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var tint: Color = .white
    /// The user declined to let MacPilot control a player.
    @Published private(set) var permissionDenied = false

    private var running = false
    private var artworkKey: String?
    private var pausedTimer: Timer?
    private var workspaceObserver: NSObjectProtocol?
    private let scriptQueue = DispatchQueue(label: "MacPilot.nowPlaying", qos: .userInitiated)
    private lazy var panel = NotchPanelController(service: self)

    /// A paused song disappears after this long.
    private static let pausedLifetime: TimeInterval = 300
    private static let separator = "\u{1F}"

    init() {
        UserDefaults.standard.register(defaults: [NowPlayingPrefs.showWithoutNotch: true])
    }

    // MARK: Lifecycle

    func start() {
        guard !running else { return }
        running = true
        let center = DistributedNotificationCenter.default()
        for player in MusicPlayer.allCases {
            center.addObserver(self, selector: #selector(playerChanged(_:)), name: player.notification, object: nil,
                               suspensionBehavior: .deliverImmediately)
        }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let self, let id = app?.bundleIdentifier, id == self.track?.player.rawValue { self.setTrack(nil) }
        }
        panel.start()
        refresh()
    }

    func stop() {
        guard running else { return }
        running = false
        DistributedNotificationCenter.default().removeObserver(self)
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        workspaceObserver = nil
        setTrack(nil)
        panel.stop()
    }

    func resetToDefaults() {
        [NowPlayingPrefs.showWithoutNotch, NowPlayingPrefs.alwaysAnimate].forEach(UserDefaults.standard.removeObject(forKey:))
    }

    // MARK: Updates

    @objc private func playerChanged(_ note: Notification) {
        guard let player = MusicPlayer.allCases.first(where: { $0.notification == note.name }) else { return }
        let info = note.userInfo ?? [:]
        func number(_ key: String) -> Double? { (info[key] as? NSNumber)?.doubleValue }
        let state = info["Player State"] as? String
        let playing = state == "Playing"
        // A paused or stopped player must not replace the one that is playing.
        if !playing, let track, track.player != player { return }

        guard state != "Stopped", let title = info["Name"] as? String, !title.isEmpty else {
            setTrack(nil)
            return
        }
        var next = NowPlayingTrack(
            player: player, title: title,
            artist: info["Artist"] as? String ?? "",
            album: info["Album"] as? String ?? "",
            duration: (number(player == .spotify ? "Duration" : "Total Time") ?? 0) / 1000,
            isPlaying: playing, position: 0
        )
        if let position = number("Playback Position") {
            next.position = position
        } else if let track, track.key == next.key {
            next.position = track.position(at: Date())
        }
        setTrack(next)
        // Music doesn't send its position, so ask for it.
        if player == .music { refresh(player) }
    }

    private func setTrack(_ next: NowPlayingTrack?) {
        if track != next { track = next }
        pausedTimer?.invalidate()
        pausedTimer = nil
        guard let next else {
            artwork = nil
            artworkKey = nil
            tint = .white
            return
        }
        if !next.isPlaying {
            let timer = Timer(timeInterval: Self.pausedLifetime, repeats: false) { [weak self] _ in self?.setTrack(nil) }
            timer.tolerance = 10
            RunLoop.main.add(timer, forMode: .common)
            pausedTimer = timer
        }
        if artworkKey != next.key {
            artworkKey = next.key
            artwork = nil
            tint = .white
            loadArtwork(for: next)
        }
    }

    /// Asks running players what they're doing. Used at start and when the player opens.
    func refresh() {
        MusicPlayer.allCases.forEach(refresh)
    }

    private func refresh(_ player: MusicPlayer) {
        let script = """
        set s to character id 31
        if player state is stopped then return "stopped"
        set t to current track
        return (player state as text) & s & (name of t) & s & (artist of t) & s & (album of t) & s & (duration of t) & s & (player position)
        """
        run(script, in: player) { [weak self] output in
            guard let self, self.running, let output else { return }
            let parts = output.components(separatedBy: Self.separator)
            guard parts.count == 6 else { return }
            // Numbers use the decimal separator of the user's region.
            func number(_ text: String) -> Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }
            let playing = parts[0] == "playing"
            if !playing, let track = self.track, track.player != player { return }
            self.setTrack(NowPlayingTrack(
                player: player, title: parts[1], artist: parts[2], album: parts[3],
                duration: player == .spotify ? number(parts[4]) / 1000 : number(parts[4]),
                isPlaying: playing, position: number(parts[5])
            ))
        }
    }

    // MARK: Controls

    func playPause() { send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }

    func seek(to seconds: Double) {
        guard var track else { return }
        track.position = seconds
        track.positionDate = Date()
        setTrack(track)
        send("set player position to \(Int(seconds))")
    }

    func openPlayer() {
        guard let player = track?.player,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.rawValue) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func send(_ command: String) {
        guard let player = track?.player else { return }
        run(command, in: player) { _ in }
    }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Artwork

    private func loadArtwork(for track: NowPlayingTrack) {
        switch track.player {
        case .spotify:
            run("return artwork url of current track", in: .spotify) { [weak self] output in
                guard let output, let url = URL(string: output), url.scheme == "https" else { return }
                URLSession.shared.dataTask(with: url) { data, _, _ in
                    DispatchQueue.main.async { self?.setArtwork(data, for: track.key) }
                }.resume()
            }
        case .music:
            run("return raw data of artwork 1 of current track", in: .music) { [weak self] output in
                self?.setArtwork(output.flatMap(Self.data(fromAppleScript:)), for: track.key)
            }
        }
    }

    private func setArtwork(_ data: Data?, for key: String) {
        guard key == artworkKey, let data,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 256,
              ] as [CFString: Any] as CFDictionary) else { return }
        artwork = NSImage(cgImage: image, size: .zero)
        tint = Self.accent(of: image)
    }

    /// Parses `«data tdtaFFD8…»`.
    static func data(fromAppleScript text: String) -> Data? {
        guard text.hasPrefix("«data "), text.hasSuffix("»") else { return nil }
        let hex = Array(text.dropFirst(10).dropLast().utf8)
        guard !hex.isEmpty, hex.count % 2 == 0 else { return nil }
        func nibble(_ c: UInt8) -> UInt8? {
            switch c {
            case 48...57: return c - 48
            case 65...70: return c - 55
            case 97...102: return c - 87
            default: return nil
            }
        }
        var data = Data(capacity: hex.count / 2)
        for i in stride(from: 0, to: hex.count, by: 2) {
            guard let high = nibble(hex[i]), let low = nibble(hex[i + 1]) else { return nil }
            data.append(high << 4 | low)
        }
        return data
    }

    /// The artwork's average color, brightened so it's readable on black.
    private static func accent(of image: CGImage) -> Color {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .white }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let color = NSColor(deviceRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
        return Color(nsColor: NSColor(deviceHue: color.hueComponent, saturation: min(color.saturationComponent, 0.7),
                                      brightness: max(color.brightnessComponent, 0.85), alpha: 1))
    }

    // MARK: AppleScript

    /// Runs a script in a player that's already open (never launches one). Calls back on the main thread.
    private func run(_ body: String, in player: MusicPlayer, completion: @escaping (String?) -> Void) {
        guard player.isRunning else { return }
        let script = "tell application id \"\(player.rawValue)\"\n\(body)\nend tell"
        scriptQueue.async { [weak self] in
            let process = Process()
            let output = Pipe(), errors = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = output
            process.standardError = errors
            guard (try? process.run()) != nil else { return }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            let ok = process.terminationStatus == 0
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
            DispatchQueue.main.async {
                guard let self else { return }
                // -1743: the user hasn't allowed MacPilot to control this app.
                let denied = message.contains("-1743")
                if (ok || denied), self.permissionDenied != denied { self.permissionDenied = denied }
                completion(ok ? text : nil)
            }
        }
    }
}
