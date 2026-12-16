import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject private var service: NowPlayingService
    @AppStorage(NowPlayingPrefs.showWithoutNotch) private var showWithoutNotch = true
    @AppStorage(NowPlayingPrefs.alwaysAnimate) private var alwaysAnimate = false

    var body: some View {
        Form {
            if service.permissionDenied {
                Section {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading) {
                            Text("Automation permission needed").fontWeight(.semibold)
                            Text("Artwork and the play buttons work only after you allow MacPilot under Privacy & Security → Automation.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open Settings…", action: NowPlayingService.openAutomationSettings)
                    }
                }
            }
            Section {
                if let track = service.track {
                    LabeledContent(track.isPlaying ? "Playing in \(track.player.name)" : "Paused in \(track.player.name)") {
                        Text(track.artist.isEmpty ? track.title : "\(track.title) – \(track.artist)").lineLimit(1)
                    }
                } else {
                    Text("Play a song in Spotify or Apple Music and it appears at the top of your screen.")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Move the pointer over it to open the player. Works with the Spotify and Music apps, not with music in a web browser.")
            }
            Section {
                Toggle("Also show on screens without a notch", isOn: $showWithoutNotch)
            } footer: {
                Text("On a MacBook's own display the player sits around the notch. Other screens get a small pill at the top.")
            }
            Section {
                Toggle("Keep the bars moving when the player is closed", isOn: $alwaysAnimate)
            } footer: {
                Text("Off uses less energy. The bars always move while the player is open.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Feature.nowPlaying.title)
    }
}
