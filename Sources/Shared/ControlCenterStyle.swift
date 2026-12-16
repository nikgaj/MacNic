import SwiftUI

/// The building blocks of the menu bar panel, styled like macOS's Control Center.
enum ControlStyle {
    static let width: CGFloat = 320
    static let spacing: CGFloat = 10
    static let corner: CGFloat = 16
}

extension View {
    /// A rounded, slightly raised tile.
    func controlTile(padding: CGFloat = 10) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: ControlStyle.corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: ControlStyle.corner, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }
}

/// An icon in a circle: filled with color when on, gray when off.
struct ControlCircle: View {
    let symbol: String
    var on = false
    var color = Color.accentColor
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(on ? Color.white : Color.primary)
            .frame(width: size, height: size)
            .background(on ? color : Color.primary.opacity(0.12), in: Circle())
    }
}

/// A tile that switches something on or off, with its state underneath the name.
struct ControlToggle<Extra: View>: View {
    let title: String
    let state: String
    let symbol: String
    var color = Color.accentColor
    @Binding var isOn: Bool
    @ViewBuilder var extra: Extra

    var body: some View {
        HStack(spacing: 0) {
            Button { isOn.toggle() } label: {
                HStack(spacing: 8) {
                    ControlCircle(symbol: symbol, on: isOn, color: color)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(.system(size: 12, weight: .semibold))
                        Text(state).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                // Inside the button, so the tile's edges are clickable too.
                .padding(8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(state)
            extra
        }
        .controlTile(padding: 0)
    }
}

/// A round button with a caption, for things that happen once.
struct ControlAction: View {
    let title: String
    let symbol: String
    var help: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ControlCircle(symbol: symbol, size: 36)
                    .overlay(Circle().fill(Color.primary.opacity(hovering ? 0.1 : 0)))
                Text(title).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help ?? title)
    }
}

/// A thick slider with its icon inside.
struct ControlSlider: View {
    let title: String
    let symbol: String
    @Binding var value: Double
    /// Number of positions, for a slider that moves in steps.
    var steps: Int?
    var onRelease: (() -> Void)?

    private let height: CGFloat = 26

    var body: some View {
        GeometryReader { geometry in
            let travel = max(geometry.size.width - height, 1)
            let level = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(Color.white)
                    .frame(width: height + travel * level)
                    .shadow(color: .black.opacity(0.2), radius: 1.5)
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.55))
                    .frame(width: height, height: height)
            }
            .contentShape(Capsule())
            .overlay(alignment: .leading) { marks(travel: travel, level: level) }
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let position = min(max((drag.location.x - height / 2) / travel, 0), 1)
                if let steps, steps > 1 {
                    let last = Double(steps - 1)
                    value = (position * last).rounded() / last
                } else {
                    value = position
                }
            }.onEnded { _ in onRelease?() })
        }
        .frame(height: height)
        .accessibilityRepresentation {
            Slider(value: $value, in: 0...1, step: steps.map { 1 / Double(max($0 - 1, 1)) } ?? 0.05) {
                Text(title)
            } onEditingChanged: { editing in
                if !editing { onRelease?() }
            }
        }
    }

    /// Small dots for the steps still ahead.
    @ViewBuilder
    private func marks(travel: CGFloat, level: Double) -> some View {
        if let steps, steps > 1 {
            ForEach(0..<steps, id: \.self) { step in
                let position = Double(step) / Double(steps - 1)
                if position > level + 0.001 {
                    Circle().fill(Color.primary.opacity(0.3)).frame(width: 3, height: 3)
                        .offset(x: height / 2 + travel * position - 1.5)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// A small pill that opens a menu.
struct ControlMenu<Items: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu { items } label: {
            // All inside the label, so the whole pill is clickable.
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title).monospacedDigit()
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            }
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Color.primary.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
