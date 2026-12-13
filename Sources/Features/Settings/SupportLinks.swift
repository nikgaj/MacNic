import AppKit
import SwiftUI

/// Where support payments go. Paste the links here when they're ready;
/// an empty link shows as "Link coming soon".
enum SupportLinks {
    /// e.g. "https://buymeacoffee.com/yourname"
    static let buyMeACoffee = ""
    /// e.g. "https://paypal.me/yourname"
    static let payPal = "https://paypal.me/xug1t"

    struct Option: Identifiable {
        let id: String
        let title: String
        let detail: String
        let icon: String
        let link: String

        var url: URL? {
            let trimmed = link.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme == "https" else { return nil }
            return url
        }
    }

    static let options: [Option] = [
        Option(id: "bmc", title: "Buy Me a Coffee", detail: "One-off or monthly, by card",
               icon: "cup.and.saucer.fill", link: buyMeACoffee),
        Option(id: "paypal", title: "PayPal", detail: "Send any amount with PayPal",
               icon: "creditcard.fill", link: payPal),
    ]
}

/// The "Support MacPilot" row for Settings: a coffee button that offers the payment options.
struct SupportSection: View {
    @State private var showingOptions = false

    var body: some View {
        Section {
            HStack(alignment: .center, spacing: Spacing.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Enjoying MacPilot?")
                    Text("MacPilot is free. If it's useful to you, you can buy me a coffee. Thank you! ☕")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button {
                    showingOptions.toggle()
                } label: {
                    Label("Buy Me a Coffee", systemImage: "cup.and.saucer.fill")
                        .fontWeight(.semibold)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color(red: 1.0, green: 0.87, blue: 0.0), in: Capsule())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showingOptions, arrowEdge: .bottom) {
                    SupportOptionsView { showingOptions = false }
                }
            }
        } header: {
            Text("Support MacPilot")
        }
    }
}

/// The choice of payment options shown after clicking the coffee button.
struct SupportOptionsView: View {
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Choose how to support").font(.headline)
            ForEach(SupportLinks.options) { option in
                let url = option.url
                Button {
                    if let url { NSWorkspace.shared.open(url) }
                    done()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: option.icon)
                            .font(.title3)
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(option.title).fontWeight(.medium)
                            Text(url == nil ? "Link coming soon" : option.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if url != nil {
                            Image(systemName: "arrow.up.right.square").foregroundStyle(.secondary)
                        }
                    }
                    .padding(8)
                    .contentShape(Rectangle())
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(url == nil)
                .opacity(url == nil ? 0.5 : 1)
                .help(url == nil ? "This link hasn't been added yet" : "Opens in your browser")
            }
            Text("Opens in your browser. MacPilot never sees payment details.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 300)
    }
}

/// A quiet "Support MacPilot" link pinned to the bottom of the sidebar.
struct SidebarSupportLink: View {
    /// Warm, muted yellow that reads in both light and dark mode.
    private static let coffee = Color(red: 0.93, green: 0.70, blue: 0.10)

    @State private var showingOptions = false
    @State private var hovering = false

    var body: some View {
        Button {
            showingOptions.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "cup.and.saucer.fill")
                    .foregroundStyle(Self.coffee)
                Text("Support MacPilot")
                    .fontWeight(.medium)
                Spacer()
                Image(systemName: "heart.fill")
                    .font(.caption2)
                    .foregroundStyle(Self.coffee.opacity(0.8))
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Self.coffee.opacity(hovering ? 0.24 : 0.14))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Self.coffee.opacity(0.35), lineWidth: 0.5)
            )
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.12), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Buy me a coffee")
        .popover(isPresented: $showingOptions, arrowEdge: .trailing) {
            SupportOptionsView { showingOptions = false }
        }
    }
}
