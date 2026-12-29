import SwiftUI

nonisolated struct NewsSource: Identifiable, Sendable {
    let name: String
    let address: String
    var id: String { address }
    init(_ name: String, _ address: String) {
        self.name = name
        self.address = address
    }
    static let all = [
        NewsSource("Billboard", "https://www.billboard.com/c/music/music-news/feed/"),
        NewsSource("France Musique", "https://www.radiofrance.fr/francemusique/rss"),
        NewsSource("NME", "https://www.nme.com/news/music/feed"),
        NewsSource("Pitchfork", "https://pitchfork.com/feed/feed-news/rss"),
        NewsSource("HotNewHipHop", "https://www.hotnewhiphop.com/feed"),
        NewsSource("Rolling Stone", "https://www.rollingstone.com/music/music-news/feed/"),
        NewsSource("Rolling Stone France", "https://www.rollingstone.fr/category/musique/feed/"),
        NewsSource("SPIN", "https://www.spin.com/feed/"),
        NewsSource("Stereogum", "https://www.stereogum.com/feed/"),
        NewsSource("The Guardian", "https://www.theguardian.com/music/rss"),
        NewsSource("Tsugi", "https://www.tsugi.fr/feed/"),
        NewsSource("Variety", "https://variety.com/v/music/feed/")
    ]
    static func selected(_ hidden: String, extra: String) -> [NewsSource] {
        let excluded = Set(hidden.components(separatedBy: "\n"))
        return all.filter { !excluded.contains($0.id) } + extra.components(separatedBy: "\n").compactMap {
            guard let url = URL(string: $0), url.scheme == "https", let host = url.host else { return nil }
            return NewsSource(host, $0)
        }
    }
}

struct SourceSettings: View {
    @AppStorage("excluded") private var hidden = ""
    @AppStorage("extraFeeds") private var extra = ""
    @AppStorage("showX") private var showX = true
    @State private var address = ""
    private var custom: [String] { extra.components(separatedBy: "\n").filter { !$0.isEmpty } }
    var body: some View {
        Form {
            Toggle(isOn: $showX) { Text(verbatim: "X / Twitter") }
            Section(Copy.filter) {
                ForEach(NewsSource.all) { source in
                    Toggle(source.name, isOn: Binding(get: {
                        !hidden.components(separatedBy: "\n").contains(source.id)
                    }, set: { enabled in
                        var values = Set(hidden.components(separatedBy: "\n"))
                        if enabled { values.remove(source.id) } else { values.insert(source.id) }
                        hidden = values.sorted().joined(separator: "\n")
                    }))
                }
            }
            Section {
                HStack {
                    TextField(text: $address) { Text(verbatim: "https://…/rss") }
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button {
                        extra = (custom + [address]).joined(separator: "\n")
                        address = ""
                    } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel(Copy.more)
                        .disabled(URL(string: address)?.scheme != "https" || URL(string: address)?.host == nil || custom.contains(address) || NewsSource.all.contains { $0.id == address })
                }
                ForEach(custom, id: \.self) { url in
                    HStack {
                        Text(url)
                        Spacer()
                        Button(role: .destructive) { extra = custom.filter { $0 != url }.joined(separator: "\n") } label: {
                            Image(systemName: "trash")
                        }.accessibilityLabel(Copy.delete)
                    }
                }
            } header: { Text(verbatim: "RSS · HTTPS") }
        }.navigationTitle(Copy.sources)
    }
}

struct SocialNews: View {
    private let accounts = ["billboard", "pitchfork", "NME", "RollingStone", "PopCrave", "chartdata", "francemusique"]
    @State private var token = ""
    @State private var posts: [Article] = []
    @State private var loading = false
    @State private var failed = false

    private struct Response: Decodable {
        struct Post: Decodable {
            let id: String
            let text: String
            let author_id: String
        }
        struct Includes: Decodable {
            struct Author: Decodable {
                let id: String
                let username: String
            }
            let users: [Author]
        }
        let data: [Post]?
        let includes: Includes?
    }

    private func load() async {
        loading = true
        failed = false
        defer { loading = false }
        var components = URLComponents(string: "https://api.x.com/2/tweets/search/recent")
        components?.queryItems = [
            URLQueryItem(name: "query", value: "(" + accounts.map { "from:" + $0 }.joined(separator: " OR ") + ") -is:retweet"),
            URLQueryItem(name: "expansions", value: "author_id"),
            URLQueryItem(name: "tweet.fields", value: "author_id"),
            URLQueryItem(name: "max_results", value: "10")
        ]
        guard let url = components?.url else { return }
        var request = URLRequest(url: url)
        request.setValue("Bearer " + token.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let result = try JSONDecoder().decode(Response.self, from: data)
            posts = (result.data ?? []).compactMap { post in
                guard let user = result.includes?.users.first(where: { $0.id == post.author_id }),
                      let url = URL(string: "https://x.com/" + user.username + "/status/" + post.id) else { return nil }
                return Article(title: post.text, source: "@" + user.username, date: .now, id: url)
            }
            failed = posts.isEmpty
        } catch { failed = true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "X / Twitter").font(.heading(20))
            ScrollView(.horizontal) {
                HStack {
                    ForEach(accounts, id: \.self) { account in
                        if let url = URL(string: "https://x.com/" + account) {
                            Link("@" + account, destination: url).padding(10).background(.quaternary, in: Capsule())
                        }
                    }
                }
            }.scrollIndicators(.hidden)
            DisclosureGroup {
                SecureField(text: $token) { Text(verbatim: "X API · Bearer token") }
                    .textInputAutocapitalization(.never).autocorrectionDisabled().padding(.vertical)
                Button(Copy.refresh) { Task { await load() } }.disabled(token.isEmpty || loading)
                if loading { ProgressView() }
                if failed { Text(Copy.offline) }
                ForEach(posts) { post in
                    Link(destination: post.id) {
                        VStack(alignment: .leading) {
                            Text(post.source).bold()
                            Text(post.title).multilineTextAlignment(.leading)
                        }.padding(.vertical, 8)
                    }
                }
            } label: { Text(verbatim: "X API") }
        }
    }
}
