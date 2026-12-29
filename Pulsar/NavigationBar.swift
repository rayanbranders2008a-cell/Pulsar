import SwiftUI

struct TabRoot: View {
    let page: Page
    @Binding var picker: Bool
    @Environment(Player.self) private var player

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if page != .discover {
                    HStack {
                        if page == .home {
                            Image(systemName: "waveform").foregroundStyle(.red)
                            Text(verbatim: "Pulsar")
                        } else { Text(page.title) }
                        Spacer()
                        if page == .profile { ProfileActions() }
                        else if page == .sounds {
                            if player.importing { ProgressView() }
                            else {
                                Button { picker = true } label: {
                                    Image(systemName: "plus").font(.title3).frame(width: 42, height: 42)
                                }.glassEffect().accessibilityLabel(Copy.add)
                            }
                        }
                    }
                    .font(.heading(31)).padding(.horizontal, 22).padding(.vertical, 10)
                }
                switch page {
                case .home: StreamingHome()
                case .sounds: Library(picker: $picker)
                case .news: News()
                case .discover: Discover()
                case .profile: Profile()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

struct PlaybackAccessory: View {
    @Environment(Player.self) private var player
    @Environment(Streaming.self) private var music
    @Binding var expanded: Bool

    var body: some View {
        if music.active {
            MusicBar()
        } else if let song = player.current {
            HStack {
                Button { expanded = true } label: { SongLabel(song: song) }
                PlayButton()
                Button { player.step(1) } label: { Image(systemName: "forward.end.fill").frame(width: 40, height: 44) }
                    .accessibilityLabel(Copy.next)
            }.padding(.horizontal, 12)
        }
    }
}

struct AccessoryPlacement: ViewModifier {
    let visible: Bool
    @Binding var expanded: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: visible) {
                PlaybackAccessory(expanded: $expanded)
            }
        } else {
            content.safeAreaInset(edge: .bottom) {
                if visible { PlaybackAccessory(expanded: $expanded).glassEffect().padding(.horizontal) }
            }
        }
    }
}
