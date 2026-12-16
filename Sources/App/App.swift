import SwiftUI

@main
struct MacNicApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let model = AppModel.shared
    @State private var selection: SidebarItem? = .overview

    var body: some Scene {
        Window("MacNic", id: "main") {
            NavigationSplitView {
                SidebarView(selection: $selection)
            } detail: {
                if let selection {
                    selection.destination
                } else {
                    ContentView()
                }
            }
            .frame(minWidth: 820, minHeight: 520)
            .background(MainWindowHook())
            .onReceive(NotificationCenter.default.publisher(for: AppWindows.navigateNotification)) { note in
                if let page = note.object as? SidebarItem { selection = page }
            }
            .environmentObject(model.features)
            .environmentObject(model.systemMonitor)
            .environmentObject(model.screenshots)
            .environmentObject(model.clipboard)
            .environmentObject(model.mouse)
            .environmentObject(model.displays)
            .environmentObject(model.hiddenIcons)
            .environmentObject(model.nowPlaying)
            .environmentObject(model.workspaces)
            .environmentObject(model.quickTools)
        }
    }
}
