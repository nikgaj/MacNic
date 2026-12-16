import AppKit
import SwiftUI

/// Square at the top, rounded at the bottom, like the notch itself.
private struct NotchShape: Shape {
    var radius: CGFloat

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.height / 2, rect.width / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct NotchPlayerView: View {
    @ObservedObject var service: NowPlayingService
    @ObservedObject var layout: NotchLayout
    @AppStorage(NowPlayingPrefs.alwaysAnimate) private var alwaysAnimate = false

    var body: some View {
        let size = layout.expanded ? layout.expandedSize : layout.compactSize
        ZStack(alignment: .top) {
            if let track = service.track {
                if layout.expanded {
                    ExpandedPlayer(track: track, service: service, topInset: layout.topInset)
                        .frame(width: layout.expandedSize.width, height: layout.expandedSize.height)
                        .transition(.opacity)
                } else {
                    compact(track)
                        .frame(width: layout.compactSize.width)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(Color.black)
        .clipShape(NotchShape(radius: layout.expanded ? 22 : 10))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    private func compact(_ track: NowPlayingTrack) -> some View {
        HStack(spacing: 8) {
            Artwork(image: service.artwork, size: layout.barHeight - 8, radius: 4)
            if layout.hasNotch {
                Spacer(minLength: layout.notchWidth)
            } else {
                Text(track.title).font(.caption).lineLimit(1).foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            PlayingBars(active: track.isPlaying, animated: alwaysAnimate, color: NSColor(service.tint))
                .frame(width: 16, height: 12)
        }
        .padding(.horizontal, 8)
        .frame(height: layout.barHeight)
    }
}

private struct ExpandedPlayer: View {
    let track: NowPlayingTrack
    @ObservedObject var service: NowPlayingService
    let topInset: CGFloat

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button(action: service.openPlayer) { Artwork(image: service.artwork, size: 56, radius: 8) }
                    .buttonStyle(.plain)
                    .help("Open \(track.player.name)")
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                    Text(track.artist.isEmpty ? track.album : track.artist)
                        .font(.callout).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 0)
                PlayingBars(active: track.isPlaying, animated: true, color: NSColor(service.tint)).frame(width: 20, height: 16)
            }
            if service.permissionDenied {
                Button("Allow MacPilot to control \(track.player.name)…", action: NowPlayingService.openAutomationSettings)
                    .controlSize(.small)
                    .frame(maxHeight: .infinity)
            } else {
                ProgressBar(track: track, tint: service.tint, seek: service.seek)
                HStack(spacing: 30) {
                    control("backward.fill", size: 15, label: "Previous", action: service.previous)
                    control(track.isPlaying ? "pause.fill" : "play.fill", size: 21, label: track.isPlaying ? "Pause" : "Play", action: service.playPause)
                    control("forward.fill", size: 15, label: "Next", action: service.next)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, topInset + 4)
        .padding(.bottom, 12)
    }

    private func control(_ symbol: String, size: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).foregroundStyle(.white)
                .frame(width: 32, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            Color.white.opacity(0.12)
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.45)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

/// Elapsed time; drag or click to seek. Redraws once a second, and only while the player is open.
private struct ProgressBar: View {
    let track: NowPlayingTrack
    let tint: Color
    let seek: (Double) -> Void
    @State private var dragged: Double?

    var body: some View {
        TimelineView(.periodic(from: track.positionDate, by: 1)) { timeline in
            let position = dragged ?? track.position(at: timeline.date)
            let fraction = track.duration > 0 ? position / track.duration : 0
            HStack(spacing: 8) {
                time(position).frame(width: 36, alignment: .trailing)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(tint).frame(width: max(4, geo.size.width * fraction))
                    }
                    .frame(height: 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { dragged = min(max(0, $0.location.x / geo.size.width), 1) * track.duration }
                        .onEnded { _ in
                            if let dragged, track.duration > 0 { seek(dragged) }
                            dragged = nil
                        })
                }
                .frame(height: 12)
                time(track.duration).frame(width: 36, alignment: .leading)
            }
        }
    }

    private func time(_ seconds: Double) -> some View {
        Text(String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60))
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
    }
}

/// Bouncing bars. A smooth Core Animation makes macOS redraw the screen 60 times a second, which
/// doubled WindowServer's CPU use, so the bars move in a few steps per second, and only if `animated`.
private struct PlayingBars: NSViewRepresentable {
    let active: Bool
    let animated: Bool
    let color: NSColor

    func makeNSView(context: Context) -> BarsView { BarsView() }

    func updateNSView(_ view: BarsView, context: Context) {
        view.color = color
        view.update(active: active, animated: animated)
    }

    static func dismantleNSView(_ view: BarsView, coordinator: ()) {
        view.update(active: false, animated: false)
    }

    final class BarsView: NSView {
        private static let still: [CGFloat] = [0.5, 1, 0.7, 0.35]
        private let bars = (0..<4).map { _ in CALayer() }
        private var active = false
        private var animated = false
        private var timer: Timer?
        var color: NSColor = .white {
            didSet { if color != oldValue { bars.forEach { $0.backgroundColor = color.cgColor } } }
        }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            bars.forEach {
                $0.backgroundColor = color.cgColor
                layer?.addSublayer($0)
            }
            setHeights(Self.still.map { _ in 0.25 })
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let width = bounds.width / CGFloat(bars.count * 2 - 1)
            for (i, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
                bar.position = CGPoint(x: width * (CGFloat(i) * 2 + 0.5), y: bounds.midY)
                bar.cornerRadius = width / 2
            }
            CATransaction.commit()
        }

        func update(active: Bool, animated: Bool) {
            guard active != self.active || animated != self.animated else { return }
            self.active = active
            self.animated = animated
            timer?.invalidate()
            timer = nil
            setHeights(active ? Self.still : Self.still.map { _ in 0.25 })
            guard active, animated else { return }
            let timer = Timer(timeInterval: 1.0 / 8, repeats: true) { [weak self] _ in
                self?.setHeights(Self.still.map { _ in .random(in: 0.25...1) })
            }
            timer.tolerance = 0.02
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        private func setHeights(_ heights: [CGFloat]) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (bar, height) in zip(bars, heights) { bar.transform = CATransform3DMakeScale(1, height, 1) }
            CATransaction.commit()
        }
    }
}
