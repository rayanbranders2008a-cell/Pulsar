import SwiftUI
import MusicKit
import WebKit

@Observable final class Streaming {
    var audio: ApplicationMusicPlayer { .shared }
    var charts: [MusicKit.Song] = []
    var results: [MusicKit.Song] = []
    var artists: [MusicKit.Artist] = []
    var playlists: [MusicKit.Playlist] = []
    var authorized = MusicAuthorization.currentStatus == .authorized
    var active = false
    var loading = false
    var searching = false
    var failed = false
    var searchFailed = false
    var playbackError: LocalizedStringKey?
    private var requestID = UUID()

    func connect() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        authorized = await MusicAuthorization.request() == .authorized
        failed = !authorized
        guard authorized else { return }
        do {
            var request = MusicCatalogChartsRequest(kinds: [.mostPlayed], types: [MusicKit.Song.self])
            request.limit = 25
            let response = try await request.response()
            charts = Array(response.songCharts.first?.items ?? [])
            failed = charts.isEmpty
        } catch { failed = true }
    }

    func search(_ query: String) async {
        let id = UUID()
        requestID = id
        results = []
        artists = []
        playlists = []
        searchFailed = false
        searching = authorized && !query.isEmpty
        guard searching else { return }
        defer { if requestID == id { searching = false } }
        do {
            try await Task.sleep(for: .milliseconds(450))
            var request = MusicCatalogSearchRequest(term: query, types: [MusicKit.Song.self, MusicKit.Artist.self, MusicKit.Playlist.self])
            request.limit = 30
            let response = try await request.response()
            try Task.checkCancellation()
            if requestID == id {
                results = Array(response.songs)
                artists = Array(response.artists)
                playlists = Array(response.playlists)
            }
        } catch { if !Task.isCancelled && requestID == id { searchFailed = true } }
    }

    func play(_ song: MusicKit.Song, list: [MusicKit.Song], local: Player) async {
        do {
            guard try await MusicSubscription.current.canPlayCatalogContent else {
                playbackError = Copy.subscription
                return
            }
            if local.playing { local.pause() }
            let queue = UserDefaults.standard.bool(forKey: "stopAfterSong") ? [song] : list
            setFade(UserDefaults.standard.integer(forKey: "fade"))
            audio.queue = ApplicationMusicPlayer.Queue(for: queue, startingAt: song)
            if UserDefaults.standard.bool(forKey: "globalShuffle") { audio.state.shuffleMode = .songs }
            try await audio.play()
            active = true
        } catch { playbackError = Copy.unavailable }
    }

    var quality: String {
        guard active, let variant = audio.state.audioVariant else { return "Auto" }
        return String(describing: variant)
    }

    func setFade(_ seconds: Int) {
        audio.transition = seconds == 0 ? .none : .crossfade(options: .init(duration: Double(seconds)))
    }

    func setShuffle(_ enabled: Bool) {
        if active { audio.state.shuffleMode = enabled ? .songs : .off }
    }

    func pauseForSleep() {
        if active { audio.pause() }
    }

    func stop() {
        if active { audio.stop() }
        active = false
    }
}

struct StreamingHome: View {
    @AppStorage("privateMode") private var privateMode = false
    @AppStorage("disableActivity") private var disableActivity = false
    @Environment(Player.self) private var player
    @Environment(Streaming.self) private var music
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                AlbumShelf()
                if music.charts.isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        Image(systemName: "music.note").font(.largeTitle)
                        Text(verbatim: "Apple Music").font(.heading(32))
                        Text(music.failed ? Copy.unavailable : Copy.subscription)
                        if music.loading { ProgressView().tint(.white) }
                        else {
                            Button(music.failed ? Copy.retry : Copy.connect) { Task { await music.connect() } }
                                .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
                        }
                    }
                    .padding(24).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white)
                    .background(LinearGradient(colors: [.pink, Color(red: 0.48, green: 0.04, blue: 0.22), .black], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 26))
                }
                let recent = player.recent.compactMap { id in player.songs.first { $0.id.uuidString == id && $0.blocked != true } }
                if !recent.isEmpty && !privateMode && !disableActivity {
                    Text(Copy.recent).font(.heading())
                    Rows(songs: Array(recent.prefix(5))).padding(.horizontal, -22)
                } else if !player.songs.isEmpty {
                    Text(Copy.sounds).font(.heading())
                    Rows(songs: Array(player.songs.filter { $0.blocked != true }.prefix(5))).padding(.horizontal, -22)
                }
                if !music.charts.isEmpty {
                    Text(Copy.charts).font(.heading())
                    CatalogRows(songs: music.charts)
                }
            }.padding(22)
        }
        .task { if music.authorized && music.charts.isEmpty { await music.connect() } }
        .refreshable { if music.authorized { await music.connect() } }
    }
}

struct YouTubeView: UIViewRepresentable {
    let id: String
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: config)
        web.scrollView.isScrollEnabled = false
        if let url = URL(string: "https://www.youtube-nocookie.com/embed/" + id + "?playsinline=1") {
            var request = URLRequest(url: url)
            if let bundle = Bundle.main.bundleIdentifier {
                request.setValue("https://" + bundle.lowercased() + "/", forHTTPHeaderField: "Referer")
            }
            web.load(request)
        }
        return web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        uiView.stopLoading()
        uiView.loadHTMLString("", baseURL: nil)
    }
}

struct CatalogRows: View {
    @Environment(Streaming.self) private var music
    @Environment(Player.self) private var player
    let songs: [MusicKit.Song]
    var remember: () -> Void = {}
    var body: some View {
        LazyVStack(spacing: 14) {
            ForEach(songs) { song in
                Button {
                    remember()
                    Task { await music.play(song, list: songs, local: player) }
                } label: {
                    HStack(spacing: 12) {
                        if let artwork = song.artwork { ArtworkImage(artwork, width: 54, height: 54).clipShape(.rect(cornerRadius: 9)) }
                        VStack(alignment: .leading) {
                            Text(song.title).bold()
                            Text(song.artistName).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        Spacer()
                        Image(systemName: "play.fill")
                    }.contentShape(Rectangle())
                }
            }
        }
    }
}

struct MusicBar: View {
    @State private var expanded = false
    @Environment(Streaming.self) private var music
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let audio = music.audio
            let playing = audio.state.playbackStatus == .playing
            HStack {
                if let entry = audio.queue.currentEntry {
                    Button { expanded = true } label: {
                        HStack {
                            if let artwork = entry.artwork { ArtworkImage(artwork, width: 42, height: 42).clipShape(.rect(cornerRadius: 8)) }
                            VStack(alignment: .leading) {
                                Text(entry.title).bold()
                                Text(entry.subtitle ?? "Apple Music").foregroundStyle(.secondary)
                            }.lineLimit(1)
                        }
                    }.accessibilityLabel(Copy.playing)
                }
                Spacer()
                Button {
                    Task {
                        do { if playing { audio.pause() } else { try await audio.play() } }
                        catch { music.playbackError = Copy.unavailable }
                    }
                } label: { Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 40, height: 44) }.accessibilityLabel(playing ? Copy.pause : Copy.play)
                Button {
                    Task { do { try await audio.skipToNextEntry() } catch { music.playbackError = Copy.error } }
                } label: { Image(systemName: "forward.end.fill").frame(width: 40, height: 44) }.accessibilityLabel(Copy.next)
                Button { music.stop() } label: { Image(systemName: "xmark").frame(width: 36, height: 44) }.accessibilityLabel(Copy.close)
            }.padding(.horizontal, 10)
        }
        .sheet(isPresented: $expanded) { MusicDetails() }
    }
}

struct MusicDetails: View {
    @Environment(Streaming.self) private var music
    @Environment(\.dismiss) private var dismiss
    @State private var seeking: Double?
    @State private var failed = false
    @AppStorage("large") private var large = false

    var body: some View {
        let audio = music.audio
        ScrollView {
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                if let entry = audio.queue.currentEntry {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack {
                            Button { dismiss() } label: { Image(systemName: "chevron.down") }.accessibilityLabel(Copy.close)
                            Spacer()
                            Text(verbatim: "Apple Music").font(.heading(18))
                            Spacer()
                            OutputPicker().frame(width: 44, height: 44)
                        }
                        if let art = entry.artwork {
                            Color.clear.aspectRatio(1, contentMode: .fit).overlay {
                                GeometryReader { proxy in
                                    ArtworkImage(art, width: proxy.size.width, height: proxy.size.width)
                                }
                            }.clipShape(.rect(cornerRadius: 22))
                        }
                        Text(entry.title).font(.heading(25))
                        Text(entry.subtitle ?? "").foregroundStyle(.secondary)
                        if case .song(let song) = entry.item {
                            if let duration = song.duration, duration > 0 {
                                Slider(value: Binding(get: { seeking ?? min(duration, max(0, audio.playbackTime)) }, set: { seeking = $0 }), in: 0...duration) { editing in
                                    if !editing, let seeking { audio.playbackTime = seeking; self.seeking = nil }
                                }
                            }
                            if let url = song.url { ShareLink(item: url) }
                        }
                        transport
                    }.padding(24).frame(maxWidth: 480)
                }
            }
        }.alert(Copy.error, isPresented: $failed) {}
    }

    private var transport: some View {
        let audio = music.audio
        let playing = audio.state.playbackStatus == .playing
        return HStack {
            Button { audio.state.shuffleMode = audio.state.shuffleMode == .songs ? .off : .songs } label: {
                Image(systemName: "shuffle").foregroundStyle(audio.state.shuffleMode == .songs ? Color.red : Color.primary)
            }.accessibilityLabel(Copy.shuffle)
            Spacer()
            Button { perform { try await audio.skipToPreviousEntry() } } label: {
                Image(systemName: "backward.end.fill")
            }.accessibilityLabel(Copy.previous)
            Spacer()
            Button {
                if playing { audio.pause() } else { perform { try await audio.play() } }
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 60, height: 60).glassEffect()
            }.accessibilityLabel(playing ? Copy.pause : Copy.play)
            Spacer()
            Button { perform { try await audio.skipToNextEntry() } } label: {
                Image(systemName: "forward.end.fill")
            }.accessibilityLabel(Copy.next)
            Spacer()
            Button { audio.state.repeatMode = audio.state.repeatMode == .one ? MusicPlayer.RepeatMode.none : .one } label: {
                Image(systemName: audio.state.repeatMode == .one ? "repeat.1" : "repeat")
            }.accessibilityLabel(Copy.loop)
        }.font(large ? .title : .title2)
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        Task { do { try await action() } catch { failed = true } }
    }
}
