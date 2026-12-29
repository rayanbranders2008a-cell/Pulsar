import SwiftUI
import MusicKit

struct Discover: View {
    @Environment(Streaming.self) private var music
    @AppStorage("keep") private var keep = true
    @Environment(Player.self) private var player
    @State private var query = ""
    @AppStorage("history") private var stored = Data()
    private var history: [String] {
        get { (try? JSONDecoder().decode([String].self, from: stored)) ?? [] }
        nonmutating set { stored = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
    private func remember() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if keep && !privateMode && !term.isEmpty { history = [term] + history.filter { $0 != term } }
    }
    static func videoID(_ text: String) -> String? {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host?.lowercased(), ["https","http"].contains(parts.scheme) else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        var id: String?
        if host == "youtu.be" { id = path.first }
        else if ["youtube.com","www.youtube.com","m.youtube.com","music.youtube.com"].contains(host) {
            if path.first == "watch" { id = parts.queryItems?.first { $0.name == "v" }?.value }
            else if path.count == 2 && ["shorts","live","embed"].contains(path[0]) { id = path[1] }
        }
        guard let id, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
        return id
    }

    enum Scope: CaseIterable, Identifiable {
        case standard, youtube, profiles
        var id: Self { self }
        var title: Text {
            switch self {
            case .standard: Text(Copy.standard)
            case .youtube: Text(verbatim: "YouTube")
            case .profiles: Text(Copy.profiles)
            }
        }
    }

    @State private var scope = Scope.standard
    @State private var submitted = ""
    @AppStorage("privateMode") private var privateMode = false
    @AppStorage("privateProfile") private var privateProfile = false
    @AppStorage("name") private var name = ""
    @AppStorage("username") private var username = ""
    @AppStorage("customTint") private var customTint = false
    @AppStorage("tintRGB") private var tintRGB = 0xED244B
    @FocusState private var focused: Bool

    private func submit() {
        remember()
        focused = false
        if scope == .youtube {
            if Self.videoID(query) != nil {
                if player.playing { player.pause() }
                music.stop()
            }
            submitted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                TextField(Copy.hint, text: $query).focused($focused)
                    .autocorrectionDisabled().submitLabel(.search).onSubmit(submit)
                Button { query = ""; submitted = ""; focused = true } label: {
                    Image(systemName: "xmark").font(.headline).frame(width: 44, height: 46)
                }.accessibilityLabel(Copy.remove).foregroundStyle(.secondary)
            }
            .padding(.leading, 20).padding(.trailing, 8)
            .background(.quaternary, in: Capsule()).padding(.horizontal, 16)
            HStack(spacing: 8) {
                ForEach(Scope.allCases) { mode in
                    let selected = scope == mode
                    Button {
                        scope = mode
                        submitted = ""
                        focused = true
                    } label: {
                        mode.title.textCase(.uppercase).font(.caption.bold()).tracking(0.7)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 16).frame(minHeight: 34)
                            .foregroundStyle(selected ? selectedText : Color.primary)
                            .background(selected ? accent : .clear, in: Capsule())
                            .overlay { Capsule().stroke(.secondary.opacity(selected ? 0 : 0.5)) }
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.horizontal, 10)
            if scope == .youtube && !submitted.isEmpty {
                if let id = Self.videoID(submitted) {
                    YouTubeView(id: id).id(id).frame(minHeight: 210, maxHeight: 280)
                    if let url = URL(string: "https://youtu.be/" + id) { Link(Copy.open, destination: url) }
                    Spacer()
                } else {
                    YouTubeResults(term: submitted).id(submitted)
                }
            } else {
                ScrollView {
                    if query.isEmpty {
                        if keep && !privateMode && !history.isEmpty {
                            DisclosureGroup(Copy.history) {
                                ForEach(history, id: \.self) { term in
                                    HStack {
                                        Button(term) { query = term; submit() }
                                        Spacer()
                                        Button { history.removeAll { $0 == term } } label: {
                                            Image(systemName: "xmark").frame(width: 44, height: 44)
                                        }.accessibilityLabel(Copy.remove)
                                    }
                                }
                            }.padding(.horizontal, 22).padding(.bottom, 8)
                        }
                    } else if scope == .youtube {
                        Button(action: submit) { Label(Copy.discover, systemImage: "magnifyingglass") }.buttonStyle(.bordered)
                    } else if scope == .profiles {
                        profileResults
                    }
                    if scope == .standard {
                        StandardCatalog(term: query.trimmingCharacters(in: .whitespacesAndNewlines), remember: remember)
                    }
                }.scrollDismissesKeyboard(.interactively)
            }
        }
        .padding(.top, 8)
        .onChange(of: query) { _, value in if value != submitted { submitted = "" } }
        .onDisappear { submitted = ""; focused = false }
        .task(id: query + String(music.authorized) + String(describing: scope)) {
            await music.search(scope == .profiles ? query : "")
        }
    }

    @Environment(\.self) private var environment
    private var accent: Color { customTint ? Color(rgb: tintRGB) : .primary }
    private var selectedText: Color {
        let c = accent.resolve(in: environment)
        return c.red * 0.299 + c.green * 0.587 + c.blue * 0.114 > 0.58 ? .black : .white
    }

    private var profileResults: some View {
        VStack(alignment: .leading, spacing: 16) {
            let identity = [name, username].joined(separator: " ")
            if !privateProfile && identity.localizedStandardContains(query) {
                NavigationLink { Profile() } label: { Label(identity, systemImage: "person.circle.fill") }
            }
            let artists = Set(player.songs.filter { $0.blocked != true }.map(\.artist).filter { $0.localizedStandardContains(query) })
            ForEach(artists.sorted(), id: \.self) { artist in
                NavigationLink {
                    SongList(songs: player.songs.filter { $0.artist == artist }).navigationTitle(artist)
                } label: { Label(artist, systemImage: "music.mic") }
            }
            ForEach(music.artists) { artist in
                if let url = artist.url { Link(destination: url) { Label(artist.name, systemImage: "person.crop.circle") } }
            }
            if artists.isEmpty && (privateProfile || !identity.localizedStandardContains(query)) && music.artists.isEmpty && !music.searching {
                Text(Copy.empty)
            }
            if music.searching { ProgressView() }
            if music.searchFailed || (!music.authorized && music.failed) { Text(Copy.unavailable) }
            if !music.authorized { Button(Copy.connect) { Task { await music.connect() } } }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
    }
}
