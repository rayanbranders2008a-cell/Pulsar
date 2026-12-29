import SwiftUI

nonisolated struct YouTubeItem: Identifiable, Sendable {
    let id: String
    let title: String
    let artist: String
    let artwork: URL?
    let album: Bool
}

// Keep the unofficial Music metadata format isolated from the views.
// Playback stays in the official embedded player, opened only after selection.
nonisolated enum YouTubeCatalog {
    private typealias Object = [String: Any]

    static func fetch(term: String, albumID: String? = nil, language: String) async throws -> [YouTubeItem] {
        let endpoint = albumID == nil ? "search" : "browse"
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/" + endpoint) else { throw URLError(.badURL) }
        var body: Object = ["context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20250101.01.00", "hl": language]]]
        if let albumID { body["browseId"] = albumID } else { body["query"] = term }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try parse(data, album: albumID != nil)
    }

    static func parse(_ data: Data, album: Bool) throws -> [YouTubeItem] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? Object,
              let contents = root["contents"] else { throw URLError(.cannotParseResponse) }
        var results: [YouTubeItem] = []
        var seen = Set<String>()
        func visit(_ node: Any) {
            if let nodes = node as? [Any] { nodes.forEach(visit); return }
            guard let object = node as? Object else { return }
            if let row = object["musicResponsiveListItemRenderer"] as? Object {
                if let item = item(row, album: album), seen.insert(item.id).inserted { results.append(item) }
                return
            }
            for child in object.values { visit(child) }
        }
        visit(contents)
        return results
    }

    private static func item(_ row: Object, album: Bool) -> YouTubeItem? {
        let columns = row["flexColumns"] as? [Object] ?? []
        let texts = columns.compactMap { column -> String? in
            let renderer = column["musicResponsiveListItemFlexColumnRenderer"] as? Object
            let text = renderer?["text"] as? Object
            let runs = text?["runs"] as? [Object] ?? []
            return runs.compactMap { $0["text"] as? String }.joined()
        }
        guard let title = texts.first, !title.isEmpty else { return nil }
        let subtitle = texts.dropFirst().first ?? ""
        let parts = subtitle.components(separatedBy: " • ")
        let artist = !album && parts.count > 1 ? parts[1] : subtitle
        let image = row["thumbnail"] as? Object
        let renderer = image?["musicThumbnailRenderer"] as? Object
        let thumb = renderer?["thumbnail"] as? Object
        let urls = thumb?["thumbnails"] as? [Object]
        let artwork = (urls?.last?["url"] as? String).flatMap(URL.init(string:))
        let playlist = row["playlistItemData"] as? Object
        if let id = playlist?["videoId"] as? String, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil {
            return YouTubeItem(id: id, title: title, artist: artist, artwork: artwork, album: false)
        }
        let navigation = row["navigationEndpoint"] as? Object
        let browse = navigation?["browseEndpoint"] as? Object
        guard let id = browse?["browseId"] as? String, id.hasPrefix("MPRE") else { return nil }
        return YouTubeItem(id: id, title: title, artist: artist, artwork: artwork, album: true)
    }
}

struct YouTubeResults: View {
    let term: String
    var album: YouTubeItem?
    @Environment(\.locale) private var locale
    @Environment(Player.self) private var player
    @Environment(Streaming.self) private var music
    @State private var items: [YouTubeItem] = []
    @State private var selected: YouTubeItem?
    @State private var loading = true
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let album {
                    AlbumCard(title: album.title, artist: album.artist, artwork: album.artwork)
                        .frame(maxWidth: .infinity)
                }
                if loading { ProgressView().frame(maxWidth: .infinity) }
                else if failed { Button(Copy.retry) { retry += 1 }.buttonStyle(.bordered) }
                else if items.isEmpty { Text(Copy.empty) }
                let albums = items.filter(\.album)
                if !albums.isEmpty && album == nil {
                    AlbumRail {
                        ForEach(albums) { item in
                            NavigationLink {
                                YouTubeResults(term: term, album: item).navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
                            } label: { AlbumCard(title: item.title, artist: item.artist, artwork: item.artwork) }
                        }
                    }
                }
                if !items.isEmpty { Text(verbatim: "YouTube Music").font(.heading(21)) }
                ForEach(items.filter { !$0.album }) { item in
                    Button {
                        if player.playing { player.pause() }
                        music.stop()
                        selected = item
                    } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: item.artwork ?? album?.artwork) { image in
                                image.resizable().scaledToFill()
                            } placeholder: { Sleeve() }
                            .frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).bold().lineLimit(2)
                                Text(item.artist.isEmpty ? album?.artist ?? "" : item.artist)
                                    .lineLimit(1).foregroundStyle(.secondary)
                            }.multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "play.fill").foregroundStyle(.tint)
                        }.foregroundStyle(.primary).contentShape(Rectangle())
                    }
                }
            }.padding(22)
        }
        .sheet(item: $selected) { video in
            NavigationStack {
                VStack(spacing: 16) {
                    YouTubeView(id: video.id).frame(minHeight: 210, maxHeight: 300)
                    Text(video.title).font(.heading(20)).padding(.horizontal)
                    Text(video.artist).foregroundStyle(.secondary)
                    if let url = URL(string: "https://youtu.be/" + video.id) { Link(Copy.open, destination: url) }
                }
                .toolbar { Button(Copy.close) { selected = nil } }
            }
        }
        .task(id: retry) {
            loading = true
            failed = false
            do {
                items = try await YouTubeCatalog.fetch(term: term, albumID: album?.id, language: locale.language.languageCode?.identifier ?? "en")
            } catch { failed = !Task.isCancelled }
            loading = false
        }
    }
}
