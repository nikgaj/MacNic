import SwiftUI

struct HiddenIconsView: View {
    @EnvironmentObject private var service: HiddenIconsService
    @AppStorage(HiddenIconsPrefs.autoHide) private var autoHide = 10.0
    @AppStorage(HiddenIconsPrefs.showOnHover) private var showOnHover = false

    var body: some View {
        Form {
            Section {
                HStack {
                    Text(service.isHidden ? "Icons are hidden" : "All icons are showing").fontWeight(.medium)
                    Spacer()
                    Button(service.isHidden ? "Show Icons" : "Hide Icons") { service.toggle() }
                }
            }

            Section("Choose what to hide") {
                Step(number: 1, text: "Click Show Icons, then find the thin line next to the arrow in your menu bar.")
                Step(number: 2, text: "Hold ⌘ and drag icons to the left of the line to hide them, or to the right to keep them visible.")
                Step(number: 3, text: "Click the arrow to hide or show everything left of the line.")
                Text("Apple's own icons, such as the clock and Control Center, can't all be moved. Icons from new apps usually appear on the hidden side.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Behavior") {
                Picker("Hide again after", selection: $autoHide) {
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                    Text("30 seconds").tag(30.0)
                    Text("Never").tag(0.0)
                }
                Toggle("Show icons when the pointer is in the menu bar", isOn: $showOnHover)
                ShortcutRecorder(action: .toggleHiddenIcons)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Feature.hiddenIcons.title)
    }
}

private struct Step: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").fontWeight(.semibold).foregroundStyle(Color.accentColor).frame(width: 16)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
