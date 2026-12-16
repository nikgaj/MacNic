import SwiftUI

enum SidebarItem: Hashable, Identifiable {
    case overview
    case stats
    case menuBar
    case battery
    case feature(Feature)
    case settings

    var id: String {
        switch self {
        case .overview: return "overview"
        case .stats: return "stats"
        case .menuBar: return "menuBar"
        case .battery: return "battery"
        case .feature(let f): return f.rawValue
        case .settings: return "settings"
        }
    }

    @ViewBuilder
    var destination: some View {
        switch self {
        case .overview: OverviewView()
        case .stats: FeatureGate(feature: .systemMonitor, showsReset: false) { StatsView() }
        case .menuBar: FeatureGate(feature: .systemMonitor, resetTitle: "Menu Bar") { MenuBarSettingsView() }
        case .battery: FeatureGate(feature: .systemMonitor, showsReset: false) { BatteryView() }
        case .feature(let feature): FeatureGate(feature: feature) { feature.view }
        case .settings: SettingsView()
        }
    }
}

extension Feature {
    @ViewBuilder
    var view: some View {
        switch self {
        case .systemMonitor: StatsView()
        case .screenshots: ScreenshotStudioView()
        case .clipboard: ClipboardView()
        case .mouse: MouseTrackpadView()
        case .displays: DisplayManagerView()
        case .hiddenIcons: HiddenIconsView()
        case .nowPlaying: NowPlayingView()
        case .workspaces: WorkspacesView()
        case .quickTools: QuickToolsView()
        }
    }
}

struct SidebarView: View {
    @Binding var selection: SidebarItem?
    @EnvironmentObject private var features: FeatureManager
    private let hasBattery = BatteryDetails.hasBattery

    var body: some View {
        let monitorOn = features.isEnabled(.systemMonitor)
        List(selection: $selection) {
            Label("Overview", systemImage: "square.grid.2x2").tag(SidebarItem.overview)

            Section("System") {
                Group {
                    Label("Stats", systemImage: "gauge.with.dots.needle.67percent").tag(SidebarItem.stats)
                    Label("Menu Bar", systemImage: "menubar.rectangle").tag(SidebarItem.menuBar)
                    if hasBattery {
                        Label("Battery", systemImage: "battery.75percent").tag(SidebarItem.battery)
                    }
                }
                .foregroundStyle(monitorOn ? .primary : .secondary)
            }

            Section("Tools") {
                ForEach(Feature.allCases.filter { $0 != .systemMonitor && !$0.isExtra }, content: row)
            }

            Section("Extras") {
                ForEach(Feature.allCases.filter(\.isExtra), content: row)
            }

            Section {
                Label("Settings", systemImage: "gear").tag(SidebarItem.settings)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                UpdateNotice()
                SidebarSupportLink()
            }
        }
        .navigationSplitViewColumnWidth(min: 190, ideal: 220)
    }

    private func row(_ feature: Feature) -> some View {
        Label(feature.title, systemImage: feature.systemImage)
            .foregroundStyle(features.isEnabled(feature) ? .primary : .secondary)
            .tag(SidebarItem.feature(feature))
    }
}

/// Shows a feature's page when enabled, otherwise an "enable" prompt.
struct FeatureGate<Content: View>: View {
    let feature: Feature
    var showsReset = true
    /// Name used on the reset button, if different from the feature's title.
    var resetTitle: String?
    @ViewBuilder var content: Content
    @EnvironmentObject private var features: FeatureManager

    var body: some View {
        Group {
            if features.isEnabled(feature) {
                content
            } else {
                VStack(spacing: Spacing.medium) {
                    Image(systemName: feature.systemImage).font(.system(size: 44)).foregroundStyle(.secondary)
                    Text(feature.title).font(.title2).fontWeight(.semibold)
                    Text(feature.summary).foregroundStyle(.secondary)
                    Button("Enable \(feature.title)") { features.setEnabled(feature, true) }
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(feature.title)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showsReset && features.isEnabled(feature) {
                ResetBar(feature: feature, title: resetTitle ?? feature.title)
            }
        }
        .toolbar {
            ToolbarItem {
                Toggle(isOn: features.binding(for: feature)) { Text("Enabled") }
                    .toggleStyle(.pilot)
                    .padding(.horizontal, 6)
                    .help("Turn \(feature.title) on or off")
            }
        }
    }
}

/// Bottom bar on every feature page with a clearly labelled reset button.
private struct ResetBar: View {
    let feature: Feature
    let title: String

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: Spacing.medium) {
                Text("Resets \(feature.resetDescription).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
                Button("Reset \(title) to Defaults…") {
                    SettingsReset.confirmAndReset(feature)
                }
            }
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }
}
