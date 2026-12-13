import SwiftUI

// MARK: - Spacing
struct Spacing {
    static let small: CGFloat = 8
    static let medium: CGFloat = 16
    static let large: CGFloat = 24
    static let extraLarge: CGFloat = 32
}

// MARK: - Typography
struct Typography {
    static let title1 = Font.largeTitle
    static let title2 = Font.title
    static let title3 = Font.headline
    static let body = Font.body
    static let caption = Font.caption
}

// MARK: - Colors
struct AppColors {
    static let primary = Color.blue
    static let secondary = Color.gray
    static let background = Color(NSColor.controlBackgroundColor)
    static let cardBackground = Color(NSColor.controlBackgroundColor)
}

// MARK: - Components
struct CardView<Content: View>: View {
    let content: Content
    
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    
    var body: some View {
        content
            .padding()
            .background(AppColors.cardBackground)
            .cornerRadius(8)
            .shadow(radius: 2)
    }
}

struct SectionHeader: View {
    let title: String
    
    init(_ title: String) {
        self.title = title
    }
    
    var body: some View {
        Text(title)
            .font(.title3)
            .fontWeight(.semibold)
            .foregroundColor(.primary)
            .padding(.vertical, Spacing.small)
    }
}
// MARK: - Switch

/// A slimmer, softer switch than the system one, with an optional On/Off caption.
struct PilotSwitchStyle: ToggleStyle {
    var showsState = true

    func makeBody(configuration: Configuration) -> some View {
        PilotSwitch(configuration: configuration, showsState: showsState)
    }
}

private struct PilotSwitch: View {
    let configuration: ToggleStyleConfiguration
    let showsState: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    private let width: CGFloat = 32
    private let height: CGFloat = 18

    var body: some View {
        let on = configuration.isOn
        Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: 7) {
                if showsState {
                    Text(on ? "On" : "Off")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(on ? .primary : .secondary)
                        .frame(minWidth: 22, alignment: .trailing)
                }
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule()
                        .fill(on ? Color.accentColor : Color.primary.opacity(hovering ? 0.22 : 0.15))
                    Capsule()
                        .strokeBorder(Color.primary.opacity(on ? 0 : 0.08), lineWidth: 0.5)
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                        .padding(2)
                }
                .frame(width: width, height: height)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(on ? "On" : "Off")
    }
}

extension ToggleStyle where Self == PilotSwitchStyle {
    /// MacPilot's compact switch with an On/Off caption.
    static var pilot: PilotSwitchStyle { PilotSwitchStyle() }
    /// MacPilot's compact switch without a caption.
    static var pilotPlain: PilotSwitchStyle { PilotSwitchStyle(showsState: false) }
}
