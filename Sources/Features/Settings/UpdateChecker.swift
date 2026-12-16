import AppKit
import SwiftUI

/// Asks GitHub once a day whether there's a newer release. It only tells the user;
/// downloading and installing stays up to them.
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    enum Status {
        case idle, checking, upToDate, failed
    }

    static let autoCheckKey = "updates.autoCheck"
    private static let lastCheckKey = "updates.lastCheck"
    private static let latestKey = "updates.latestVersion"

    private static let api = URL(string: "https://api.github.com/repos/nikgaj/MacPilot/releases/latest")!
    private static let downloadPage = URL(string: "https://github.com/nikgaj/MacPilot/releases/latest")!
    private static let day: TimeInterval = 24 * 60 * 60

    /// The newer version, if there is one.
    @Published private(set) var available: String?
    @Published private(set) var status = Status.idle

    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private let defaults = UserDefaults.standard
    private var timer: Timer?

    private init() {
        defaults.register(defaults: [Self.autoCheckKey: true])
        // Remembered from an earlier check, so the notice survives a restart.
        if let latest = defaults.string(forKey: Self.latestKey), Self.isNewer(latest, than: currentVersion) {
            available = latest
        }
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in self?.checkIfDue() }
        timer.tolerance = 30 * 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Stay out of the way while the Mac is still starting up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.checkIfDue() }
    }

    func checkIfDue() {
        guard defaults.bool(forKey: Self.autoCheckKey) else { return }
        let last = defaults.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
        // A date in the future means the clock was changed; check again then too.
        if abs(last.timeIntervalSinceNow) >= Self.day { check() }
    }

    func check() {
        guard status != .checking else { return }
        status = .checking
        var request = URLRequest(url: Self.api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MacPilot", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let version = ok ? data.flatMap(Self.version(fromResponse:)) : nil
            DispatchQueue.main.async { self?.finish(version) }
        }.resume()
    }

    private func finish(_ latest: String?) {
        guard let latest else {
            status = .failed
            return
        }
        defaults.set(Date(), forKey: Self.lastCheckKey)
        defaults.set(latest, forKey: Self.latestKey)
        available = Self.isNewer(latest, than: currentVersion) ? latest : nil
        status = available == nil ? .upToDate : .idle
    }

    func openDownloadPage() {
        NSWorkspace.shared.open(Self.downloadPage)
    }

    // MARK: Versions

    static func version(fromResponse data: Data) -> String? {
        struct Release: Decodable { let tag_name: String }
        guard let tag = try? JSONDecoder().decode(Release.self, from: data).tag_name else { return nil }
        // "v1.2.0" → "1.2.0". Anything that isn't a plain version number is ignored.
        let version = String(tag.drop { !$0.isASCII || !$0.isNumber })
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        return !parts.isEmpty && parts.allSatisfy({ Int($0) != nil }) ? version : nil
    }

    static func isNewer(_ version: String, than current: String) -> Bool {
        let a = version.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// The "Updates" section in Settings.
struct UpdateSection: View {
    @ObservedObject private var updates = UpdateChecker.shared
    @AppStorage(UpdateChecker.autoCheckKey) private var autoCheck = true

    var body: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if let version = updates.available {
                        Text("MacPilot \(version) is available").fontWeight(.medium)
                        Text("You have \(updates.currentVersion). Download it, quit MacPilot, then replace the app in Applications.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("MacPilot \(updates.currentVersion)")
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if updates.available != nil {
                    Button("Download…", action: updates.openDownloadPage).buttonStyle(.borderedProminent)
                } else {
                    Button("Check Now", action: updates.check).disabled(updates.status == .checking)
                }
            }
            Toggle("Check for updates once a day", isOn: $autoCheck)
                .onChange(of: autoCheck) { on in if on { updates.checkIfDue() } }
        } header: {
            Text("Updates")
        } footer: {
            Text("Asks GitHub for the newest version number. MacPilot sends no personal data, though GitHub sees your IP address like any website. Nothing is installed automatically.")
        }
    }

    private var message: String {
        switch updates.status {
        case .idle: return "Your installed version."
        case .checking: return "Checking…"
        case .upToDate: return "You have the newest version."
        case .failed: return "Couldn't check right now. Try again later."
        }
    }
}

/// A one-line notice, shown only when there's an update.
struct UpdateNotice: View {
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        if let version = updates.available {
            Button(action: updates.openDownloadPage) {
                Label("MacPilot \(version) is available", systemImage: "arrow.down.circle.fill")
                    .font(.callout)
                    .foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .help("Open the download page")
        }
    }
}
