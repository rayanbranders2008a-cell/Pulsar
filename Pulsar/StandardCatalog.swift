import SwiftUI

// Standard uses only public catalog metadata. The provider handles streaming.
nonisolated enum DeezerCatalog {
    struct Artist: Decodable, Sendable {
        let name: String
    }

    struct Album: Decodable, Identifiable, Sendable {
        let id: Int64
        let title: String
        let artist: Artist
        let coverBig: URL?
        let coverMedium: URL?
        let link: URL
        var artwork: URL? { coverBig ?? coverMedium }
    }

    struct Track: Decodable, Identifiable, Sendable {
        struct Cover: Decodable, Sendable { let coverMedium: URL? }
        let id: Int64
        let title: String
        let artist: Artist
        let album: Cover?
        let link: URL
        let duration: Int?
    }

    private struct Page<Item: Decodable>: Decodable {
        let data: [Item]
        let total: Int?
    }

    private static func page<Item: Decodable>(_ path: String, term: String = "", limit: Int, index: Int = 0) async throws -> Page<Item> {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.deezer.com"
        components.path = "/" + path
        var params = [URLQueryItem(name: "limit", value: String(limit)),
                      URLQueryItem(name: "index", value: String(index))]
        if !term.isEmpty { params.append(URLQueryItem(name: "q", value: term)) }
        components.queryItems = params
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Page<Item>.self, from: data)
    }

    static func albums(_ term: String) async throws -> [Album] {
        let result: Page<Album> = try await page(term.isEmpty ? "chart/0/albums" : "search/album", term: term, limit: 20)
        return result.data
    }

    static func tracks(_ term: String) async throws -> [Track] {
        let result: Page<Track> = try await page(term.isEmpty ? "chart/0/tracks" : "search/track", term: term, limit: 25)
        return result.data
    }

    static func songs(in album: Album) async throws -> [Track] {
        var tracks: [Track] = []
        repeat {
            let result: Page<Track> = try await page("album/\(album.id)/tracks", limit: 100, index: tracks.count)
            tracks.append(contentsOf: result.data)
            if result.data.isEmpty || tracks.count >= (result.total ?? tracks.count) { break }
            try Task.checkCancellation()
        } while true
        return tracks
    }
}

struct StandardCatalog: View {
    @Environment(Player.self) private var player
    let term: String
    let remember: () -> Void
    @State private var albums: [DeezerCatalog.Album] = []
    @State private var tracks: [DeezerCatalog.Track] = []
    @State private var loading = true
    @State private var failed = false
    @State private var retry = 0

    private struct LocalAlbum: Hashable {
        let name: String
        let artist: String
    }

    var body: some View {
        let available = player.songs.filter { $0.blocked != true }
        let matches = available.filter {
            term.isEmpty || [$0.title, $0.artist, $0.album].joined(separator: " ").localizedStandardContains(term)
        }
        let grouped = Dictionary(grouping: available.filter { !$0.album.isEmpty }) {
            LocalAlbum(name: $0.album, artist: $0.artist)
        }
        let keys = Set(matches.filter { !$0.album.isEmpty }.map { LocalAlbum(name: $0.album, artist: $0.artist) })
        VStack(alignment: .leading, spacing: 18) {
            if !albums.isEmpty || !keys.isEmpty {
                AlbumRail {
                    ForEach(keys.sorted { ($0.name, $0.artist) < ($1.name, $1.artist) }, id: \.self) { key in
                        let list = grouped[key] ?? []
                        NavigationLink {
                            SongList(songs: list).navigationTitle(key.name)
                        } label: {
                            AlbumCard(title: key.name, artist: key.artist, artwork: nil, local: list.first)
                        }.simultaneousGesture(TapGesture().onEnded { remember() })
                    }
                    ForEach(albums) { album in
                        NavigationLink {
                            DeezerAlbumView(album: album)
                        } label: {
                            AlbumCard(title: album.title, artist: album.artist.name, artwork: album.artwork)
                        }.simultaneousGesture(TapGesture().onEnded { remember() })
                    }
                }
            }
            if loading { ProgressView().frame(maxWidth: .infinity) }
            if failed {
                Button { retry += 1 } label: { Label(Copy.retry, systemImage: "arrow.clockwise") }
                    .buttonStyle(.bordered)
            }
            if !matches.isEmpty && !term.isEmpty {
                Text(Copy.local).font(.heading(21))
                Rows(songs: matches).padding(.horizontal, -22).simultaneousGesture(TapGesture().onEnded { remember() })
            }
            if !tracks.isEmpty {
                HStack {
                    Text(term.isEmpty ? Copy.charts : Copy.songs).font(.heading(22))
                    Spacer()
                    Text(verbatim: "Deezer").font(.subheadline).foregroundStyle(.secondary)
                }
                DeezerRows(tracks: tracks, remember: remember)
            } else if !loading && !failed && albums.isEmpty && matches.isEmpty {
                Text(Copy.empty)
            }
            if term.isEmpty && !matches.isEmpty {
                Text(Copy.local).font(.heading(21))
                Rows(songs: Array(matches.prefix(5))).padding(.horizontal, -22)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .task(id: term + ":" + String(retry)) {
            loading = true
            failed = false
            albums = []
            tracks = []
            if !term.isEmpty {
                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            }
            async let albumRequest = try? DeezerCatalog.albums(term)
            async let trackRequest = try? DeezerCatalog.tracks(term)
            let (records, songs) = await (albumRequest, trackRequest)
            guard !Task.isCancelled else { return }
            albums = records ?? []
            tracks = songs ?? []
            failed = records == nil || songs == nil
            loading = false
        }
    }
}

private struct DeezerAlbumView: View {
    let album: DeezerCatalog.Album
    @State private var tracks: [DeezerCatalog.Track] = []
    @State private var loading = true
    @State private var retry = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                AsyncImage(url: album.artwork) { image in
                    image.resizable().scaledToFit()
                } placeholder: { Sleeve() }
                .frame(maxWidth: 310).clipShape(.rect(cornerRadius: 16))
                Text(album.title).font(.heading()).multilineTextAlignment(.center)
                Text(album.artist.name).foregroundStyle(.secondary)
                Link(destination: album.link) {
                    Label { Text(verbatim: "Deezer") } icon: { Image(systemName: "arrow.up.right") }
                }.buttonStyle(.bordered)
                if loading { ProgressView() }
                else if tracks.isEmpty { Button(Copy.retry) { retry += 1 } }
                else { DeezerRows(tracks: tracks, cover: album.artwork) }
            }.padding(22)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: retry) {
            loading = true
            tracks = (try? await DeezerCatalog.songs(in: album)) ?? []
            loading = false
        }
    }
}

private struct DeezerRows: View {
    let tracks: [DeezerCatalog.Track]
    var cover: URL?
    var remember: () -> Void = {}

    var body: some View {
        LazyVStack(spacing: 14) {
            ForEach(tracks) { song in
                Link(destination: song.link) {
                    HStack(spacing: 12) {
                        AsyncImage(url: song.album?.coverMedium ?? cover) { image in
                            image.resizable().scaledToFill()
                        } placeholder: { Sleeve() }
                        .frame(width: 50, height: 50).clipShape(.rect(cornerRadius: 9))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(song.title).bold()
                            Text(song.artist.name).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        Spacer()
                        if let duration = song.duration {
                            Text(String(format: "%d:%02d", duration / 60, duration % 60))
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Image(systemName: "arrow.up.right").font(.caption)
                    }.foregroundStyle(.primary).contentShape(Rectangle())
                }.simultaneousGesture(TapGesture().onEnded { remember() })
            }
        }
    }
}
