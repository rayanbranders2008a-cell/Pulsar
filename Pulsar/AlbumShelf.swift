import SwiftUI
import MusicKit

struct AlbumCard: View {
    let title: String
    let artist: String
    let artwork: URL?
    var local: Song?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Sleeve(song: local)
                if let artwork {
                    AsyncImage(url: artwork) { result in
                        if let image = result.image { image.resizable().scaledToFill() }
                    }
                }
            }
            .frame(width: 156, height: 156).clipShape(.rect(cornerRadius: 10))
            Text(title).font(.heading(15)).lineLimit(1)
            Text(artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }.frame(width: 156, alignment: .leading).foregroundStyle(.primary)
    }
}

struct AlbumRail<Cards: View>: View {
    @ViewBuilder let cards: () -> Cards
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            NavigationLink {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 156), spacing: 12)], spacing: 22) {
                        cards()
                    }.padding(.horizontal, 16).padding(.vertical)
                }
                .navigationTitle(Copy.albums)
            } label: {
                HStack {
                    Text(Copy.albums).font(.heading()).foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.title3.bold())
                        .frame(width: 44, height: 44)
                }.contentShape(Rectangle())
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 13) { cards() }
                    .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }.buttonStyle(.plain)
    }
}

nonisolated struct StoreAlbum: Identifiable, Sendable {
    let id: String
    let title: String
    let artist: String
    let artwork: URL?
    let url: URL

    private struct Chart: Decodable {
        struct Feed: Decodable { let results: [Item] }
        struct Item: Decodable {
            let id, name, artistName: String
            let artworkUrl100: URL?
            let url: URL
        }
        let feed: Feed
    }

    private struct Search: Decodable {
        struct Item: Decodable {
            let collectionId: Int
            let collectionName, artistName: String
            let artworkUrl100: URL?
            let collectionViewUrl: URL?
        }
        let results: [Item]
    }

    private static func cover(_ url: URL?) -> URL? {
        guard let url else { return nil }
        return URL(string: url.absoluteString.replacingOccurrences(of: "100x100", with: "400x400")) ?? url
    }

    static func fetch(term: String, region: String) async throws -> [Self] {
        let country = region.lowercased()
        if term.isEmpty {
            guard let url = URL(string: "https://rss.marketingtools.apple.com/api/v2/" + country + "/music/most-played/25/albums.json") else { return [] }
            let (data, _) = try await URLSession.shared.data(from: url)
            return try JSONDecoder().decode(Chart.self, from: data).feed.results.map {
                Self(id: $0.id, title: $0.name, artist: $0.artistName, artwork: cover($0.artworkUrl100), url: $0.url)
            }
        }
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: term), URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "entity", value: "album"), URLQueryItem(name: "limit", value: "12")
        ]
        guard let url = components?.url else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(Search.self, from: data).results.compactMap {
            guard let url = $0.collectionViewUrl else { return nil }
            return Self(id: String($0.collectionId), title: $0.collectionName, artist: $0.artistName,
                        artwork: cover($0.artworkUrl100), url: url)
        }
    }
}

struct AlbumShelf: View {
    @Environment(Player.self) private var player
    var term = ""
    var remember: () -> Void = {}
    @State private var online: [StoreAlbum] = []
    @State private var loading = false

    private struct GroupKey: Hashable {
        let album: String
        let artist: String
    }
    private var groups: [GroupKey: [Song]] {
        let available = player.songs.filter { $0.blocked != true && !$0.album.isEmpty }
        let grouped = Dictionary(grouping: available) { GroupKey(album: $0.album, artist: $0.artist) }
        return grouped.filter { key, songs in
            term.isEmpty || ([key.album, key.artist] + songs.map(\.title)).joined(separator: " ").localizedStandardContains(term)
        }
    }
    var body: some View {
        let items = groups
        VStack(spacing: 0) {
            if !items.isEmpty || !online.isEmpty {
                AlbumRail {
                    ForEach(items.keys.sorted { ($0.album, $0.artist) < ($1.album, $1.artist) }, id: \.self) { key in
                        let list = items[key] ?? []
                        NavigationLink {
                            SongList(songs: list).navigationTitle(key.album)
                        } label: {
                            AlbumCard(title: key.album, artist: key.artist, artwork: nil, local: list.first)
                        }.simultaneousGesture(TapGesture().onEnded { remember() })
                    }
                    ForEach(online) { album in
                        NavigationLink {
                            AlbumDetails(album: album)
                        } label: {
                            AlbumCard(title: album.title, artist: album.artist, artwork: album.artwork)
                        }.simultaneousGesture(TapGesture().onEnded { remember() })
                    }
                }
            } else if loading {
                ProgressView().frame(maxWidth: .infinity)
            }
        }.task(id: term) {
            online = []
            loading = true
            defer { if !Task.isCancelled { loading = false } }
            do {
                if !term.isEmpty { try await Task.sleep(for: .milliseconds(550)) }
                let results = try await StoreAlbum.fetch(term: term, region: Locale.current.region?.identifier ?? "US")
                try Task.checkCancellation()
                let known = Set(items.keys.map { ($0.artist + "|" + $0.album).lowercased() })
                online = results.filter { !known.contains(($0.artist + "|" + $0.title).lowercased()) }
            } catch { if !Task.isCancelled { online = [] } }
        }
    }
}

private struct AlbumDetails: View {
    @Environment(Streaming.self) private var music
    let album: StoreAlbum
    @State private var tracks: [MusicKit.Song] = []
    @State private var loading = false
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                AsyncImage(url: album.artwork) { image in
                    image.resizable().scaledToFit()
                } placeholder: { Sleeve() }
                .frame(maxWidth: 320).clipShape(.rect(cornerRadius: 16))
                Text(album.title).font(.heading()).multilineTextAlignment(.center)
                Text(album.artist).foregroundStyle(.secondary)
                Link(destination: album.url) {
                    Label { Text(verbatim: "Apple Music") } icon: { Image(systemName: "arrow.up.right") }
                }
                if !music.authorized {
                    Button(Copy.connect) { Task { await music.connect() } }.buttonStyle(.bordered)
                } else if loading { ProgressView() }
                else if tracks.isEmpty { Text(Copy.unavailable) }
                else { CatalogRows(songs: tracks) }
            }.padding(22)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: music.authorized) {
            guard music.authorized else { return }
            loading = true
            defer { loading = false }
            do {
                let request = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: MusicItemID(album.id))
                guard let record = try await request.response().items.first else { return }
                let loaded = try await record.with([.tracks])
                tracks = loaded.tracks?.compactMap { if case .song(let song) = $0 { return song }; return nil } ?? []
            } catch { tracks = [] }
        }
    }
}
