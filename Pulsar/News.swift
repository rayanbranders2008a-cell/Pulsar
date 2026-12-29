import SwiftUI

nonisolated struct Article: Identifiable, Sendable {
    let title: String
    let source: String
    let date: Date
    let id: URL
}

nonisolated final class FeedReader: NSObject, XMLParserDelegate {
    private var articles: [Article] = []
    private var fields: [String: String] = [:]
    private var field = ""
    private var inside = false
    private let source: String
    private let formatter = DateFormatter()

    init(source: String) {
        self.source = source
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
    }

    static func fetch(_ name: String, _ address: String) async -> [Article] {
        guard let url = URL(string: address),
              let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)) else { return [] }
        let reader = FeedReader(source: name)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        _ = parser.parse()
        return reader.articles
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if elementName == "item" { inside = true; fields = [:] }
        field = elementName
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inside && ["title", "link", "pubDate"].contains(field) { fields[field, default: ""] += string }
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        self.parser(parser, foundCharacters: String(decoding: data, as: UTF8.self))
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        field = ""
        guard elementName == "item" else { return }
        inside = false
        let values = fields.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let title = values["title"], let link = values["link"], let url = URL(string: link),
              url.scheme == "https" else { return }
        articles.append(Article(title: title, source: source, date: formatter.date(from: values["pubDate"] ?? "") ?? .distantPast, id: url))
    }
}

struct News: View {
    @State private var articles: [Article] = []
    @State private var loading = true
    @AppStorage("automatic") private var automatic = true
    @AppStorage("excluded") private var hidden = ""
    @AppStorage("extraFeeds") private var extra = ""
    @AppStorage("showX") private var showX = true
    private func refresh() async {
        let sources = NewsSource.selected(hidden, extra: extra)
        let all = await withTaskGroup(of: [Article].self) { group in
            for source in sources {
                group.addTask { await FeedReader.fetch(source.name, source.address) }
            }
            var items: [Article] = []
            for await batch in group { items.append(contentsOf: batch) }
            return items
        }
        guard !Task.isCancelled else { return }
        var seen = Set<URL>()
        articles = all.filter { seen.insert($0.id).inserted }.sorted { $0.date > $1.date }
        loading = false
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                NavigationLink { SourceSettings() } label: {
                    Label(Copy.sources, systemImage: "slider.horizontal.3")
                }
                if showX { SocialNews() }
                if loading { ProgressView().frame(maxWidth: .infinity) }
                else if articles.isEmpty {
                    Text(Copy.offline)
                    Button(Copy.retry) { Task { loading = true; await refresh() } }
                }
                ForEach(articles) { article in
                    Link(destination: article.id) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(article.source).bold().foregroundStyle(.red)
                                Spacer()
                                if article.date != .distantPast { Text(article.date, style: .relative).foregroundStyle(.secondary) }
                                Image(systemName: "arrow.up.right")
                            }
                            Text(article.title).font(.heading(20)).multilineTextAlignment(.leading)
                        }
                    }
                    Divider()
                }
            }.padding(22)
        }.refreshable { await refresh() }.task(id: hidden + extra + String(automatic)) {
            while !Task.isCancelled {
                await refresh()
                guard automatic else { break }
                do { try await Task.sleep(for: .seconds(900)) } catch { break }
            }
        }
    }
}
