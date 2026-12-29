import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

extension Font {
    static func heading(_ size: CGFloat = 24) -> Font {
        .custom("Manrope", size: size, relativeTo: .title2).weight(.heavy)
    }
}

enum Page: String, CaseIterable, Identifiable {
    case home = "house", discover = "magnifyingglass", sounds = "plus", news = "folder", profile = "person"
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .home: Copy.home
        case .sounds: Copy.sounds
        case .news: Copy.news
        case .discover: Copy.discover
        case .profile: Copy.profile
        }
    }
}

struct ContentView: View {
    @Environment(Player.self) private var player
    @Environment(Streaming.self) private var music
    @State private var page = Page.home
    @State private var picker = false
    @State private var expanded = false
    @AppStorage("welcome") private var welcome = true
    @AppStorage("language") private var language = ""
    @AppStorage("theme") private var theme = 0
    @AppStorage("customTint") private var customTint = false
    @AppStorage("tintRGB") private var tintRGB = 0xED244B
    @AppStorage("contrast") private var contrast = false

    @AppStorage("filled") private var filled = false
    @AppStorage("haptic") private var haptic = true
    @AppStorage("motion") private var motion = false
    @AppStorage("solid") private var solid = false

    var body: some View {
        TabView(selection: $page) {
            ForEach(Page.allCases) { tab in
                Tab(value: tab) {
                    TabRoot(page: tab, picker: $picker)
                } label: {
                    Image(systemName: tab.rawValue)
                        .symbolVariant(filled || tab == page ? .fill : .none)
                }
                .accessibilityLabel(tab.title)
            }
        }
        .tabViewStyle(.tabBarOnly)
        .modifier(AccessoryPlacement(visible: music.active || player.current != nil, expanded: $expanded))
        .sensoryFeedback(.selection, trigger: page) { _, _ in haptic }
        .transaction { if motion { $0.disablesAnimations = true } }
        .toolbarBackground(solid ? Color(uiColor: .secondarySystemBackground) : .clear, for: .tabBar)
        .toolbarBackground(solid ? .visible : .automatic, for: .tabBar)
        .fileImporter(isPresented: $picker, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): Task { await player.add(urls) }
            case .failure: player.failure = Copy.failed
            }
        }
        .fullScreenCover(isPresented: $expanded) { NowPlaying() }
        .fullScreenCover(isPresented: $welcome) {
            Welcome { page = .sounds }
        }
        .alert(music.playbackError ?? Copy.error, isPresented: Binding(get: { music.playbackError != nil }, set: { if !$0 { music.playbackError = nil } })) {}
        .alert(player.failure ?? Copy.error, isPresented: Binding(get: { player.failure != nil }, set: { if !$0 { player.failure = nil } })) {}
        .environment(player)
        .environment(\.locale, language.isEmpty ? .autoupdatingCurrent : Locale(identifier: language))
        .preferredColorScheme(theme == 0 ? nil : theme == 1 ? .light : .dark)
        .font(.custom("AtkinsonHyperlegibleNext-Regular", size: 17, relativeTo: .body))
        .tint(customTint ? Color(rgb: tintRGB) : .primary)
        .fontWeight(contrast ? .semibold : .regular)
    }
}

struct Sleeve: View {
    var song: Song? = nil
    var body: some View {
        if let image = song?.image {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped()
        } else {
            ZStack {
                LinearGradient(colors: [Color(red: 1, green: 0.56, blue: 0.17), .red, .pink, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    let r = min(size.width, size.height) * 0.42
                    context.translateBy(x: size.width * 0.5, y: size.height * 0.5)
                    for _ in 0..<42 {
                        let path = Path(ellipseIn: CGRect(x: -r, y: -r * 0.44, width: r * 2, height: r * 0.88))
                        context.stroke(path, with: .color(.white.opacity(0.78)), lineWidth: max(0.5, r / 115))
                        context.rotate(by: .degrees(180 / 42.0))
                    }
                }
                Image(systemName: "waveform").resizable().scaledToFit().frame(maxWidth: 48).scaleEffect(0.7).foregroundStyle(.white)
            }.aspectRatio(1, contentMode: .fit)
        }
    }
}

struct Welcome: View {
    var onContinue: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack {
                    Text(verbatim: "Pulsar").font(.heading(27))
                    Spacer()
                    if onContinue != nil { Button(Copy.skip) { dismiss() } }
                }
                Sleeve().clipShape(.rect(cornerRadius: 30)).padding(.vertical, 12)
                Text(Copy.welcome).font(.heading(37))
                Text(verbatim: "Apple Music  ·  YouTube").font(.heading(20))
                Text(Copy.guide).foregroundStyle(.secondary)
                Button { onContinue?(); dismiss() } label: {
                    Text(onContinue == nil ? Copy.close : Copy.sounds).bold().frame(maxWidth: .infinity).padding(10)
                }.buttonStyle(.borderedProminent).tint(.red)
            }.multilineTextAlignment(.center).padding(26).frame(maxWidth: 500)
        }
    }
}

struct Library: View {
    @Environment(Player.self) private var player
    @Binding var picker: Bool
    var body: some View {
        ScrollView {
            if player.songs.isEmpty {
                VStack(spacing: 16) {
                    Sleeve().clipShape(.rect(cornerRadius: 22))
                    Text(Copy.none).font(.heading())
                    Text(Copy.guide).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button { picker = true } label: {
                        Label(Copy.add, systemImage: "plus").padding(7)
                    }.buttonStyle(.borderedProminent).tint(.red).disabled(player.importing)
                }.padding(24).frame(maxWidth: 440)
            } else {
                VStack(alignment: .leading, spacing: 24) {
                    Shelf(title: Copy.albums, albums: true)
                    Shelf(title: Copy.artists, albums: false)
                    NavigationLink {
                        SongList(songs: player.songs.filter(\.liked)).navigationTitle(Copy.favorites)
                    } label: {
                        Label(Copy.favorites, systemImage: "heart.fill").foregroundStyle(.red)
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.padding(.horizontal, 22)
                    Text(Copy.songs).font(.heading()).padding(.horizontal, 22)
                    Rows(songs: player.songs)
                }.padding(.vertical)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Shelf: View {
    @Environment(Player.self) private var player
    let title: LocalizedStringKey
    let albums: Bool
    var body: some View {
        let groups = Dictionary(grouping: player.songs.filter { $0.blocked != true }) { albums ? $0.album : $0.artist }
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.heading()).padding(.leading, 22)
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(groups.keys.sorted(), id: \.self) { key in
                        let list = groups[key] ?? []
                        let label = key.isEmpty ? Text(albums ? Copy.album : Copy.artist) : Text(verbatim: key)
                        NavigationLink {
                            SongList(songs: list).navigationTitle(label)
                        } label: {
                            VStack(alignment: albums ? .leading : .center) {
                                Sleeve(song: list.first).clipShape(.rect(cornerRadius: albums ? 12 : 60))
                                label.bold().lineLimit(1)
                            }.frame(width: albums ? 158 : 104)
                        }
                    }
                }.padding(.horizontal, 22)
            }.scrollIndicators(.hidden)
        }
    }
}

struct SongList: View {
    @Environment(Player.self) private var player
    let songs: [Song]
    var body: some View {
        let visible = player.songs.filter { song in song.blocked != true && songs.contains { $0.id == song.id } }
        ScrollView {
            if visible.isEmpty { Text(Copy.none) }
            Rows(songs: visible)
        }
    }
}

struct SongLabel: View {
    @AppStorage("thumbs") private var thumbs = true
    @AppStorage("length") private var length = false
    @State private var seconds = 0
    let song: Song
    var body: some View {
        HStack(spacing: 12) {
            if thumbs { Sleeve(song: song).frame(width: 42, height: 42).clipShape(.rect(cornerRadius: 9)) }
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).bold()
                if song.artist.isEmpty { Text(Copy.artist).foregroundStyle(.secondary) }
                else { Text(song.artist).foregroundStyle(.secondary) }
            }.lineLimit(1)
            Spacer()
            if length {
                Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                    .monospacedDigit().foregroundStyle(.secondary)
                    .task(id: song.id) {
                        if let duration = try? await AVURLAsset(url: song.url).load(.duration), duration.seconds.isFinite {
                            seconds = Int(duration.seconds)
                        }
                    }
            }
        }.contentShape(Rectangle())
    }
}

struct Rows: View {
    @Environment(Streaming.self) private var music
    @Environment(Player.self) private var player
    let songs: [Song]
    @State private var deletion: Song?
    @State private var showEQ = false
    @State private var swiped: UUID?
    @AppStorage("showEQ") private var includeEQ = false
    @AppStorage("swipe") private var swipe = true
    var body: some View {
        LazyVStack(spacing: 14) {
            ForEach(songs.filter { $0.blocked != true }) { song in
                HStack {
                    Button { music.stop(); player.select(song, in: songs) } label: { SongLabel(song: song) }
                    if player.current?.id == song.id { Image(systemName: "waveform").foregroundStyle(.red) }
                    if swiped == song.id && swipe {
                        Button(role: .destructive) { deletion = song } label: { Image(systemName: "trash") }
                            .accessibilityLabel(Copy.delete)
                        ShareLink(item: song.url).labelStyle(.iconOnly)
                    }
                    Menu {
                        if includeEQ { Button(Copy.eq, systemImage: "slider.vertical.3") { showEQ = true } }
                        Button(Copy.block, systemImage: "eye.slash") { player.block(song, enabled: true) }
                        Button(song.liked ? Copy.unlike : Copy.like, systemImage: "heart") {
                            if let i = player.songs.firstIndex(where: { $0.id == song.id }) {
                                player.songs[i].liked.toggle()
                                player.save()
                            }
                        }
                        ShareLink(item: song.url)
                        Button(Copy.delete, systemImage: "trash", role: .destructive) { deletion = song }
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                }
                .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                    guard swipe && abs(value.translation.width) > abs(value.translation.height) * 2 else { return }
                    swiped = value.translation.width < 0 ? song.id : nil
                })
            }
        }.padding(.horizontal, 22)
        .sheet(isPresented: $showEQ) { NavigationStack { EqualizerSettings() }.presentationDragIndicator(.visible) }
        .confirmationDialog(Copy.delete, isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), presenting: deletion) { song in
            Button(Copy.delete, role: .destructive) { player.remove(song) }
        } message: { song in Text(song.title) }
    }
}

