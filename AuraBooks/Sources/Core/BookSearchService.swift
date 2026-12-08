import Foundation

@MainActor
final class BookSearchService: ObservableObject {
    @Published var results: [BookItem] = []
    @Published var isSearching: Bool = false
    @Published var lastError: String?
    @Published var activeQuery: String = ""

    private var hasLoadedFeatured = false
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    func loadFeaturedIfNeeded(store: SourceStore) async {
        guard !hasLoadedFeatured, results.isEmpty else { return }
        hasLoadedFeatured = true

        guard store.enableGutenberg else { return }
        isSearching = true
        defer { isSearching = false }

        do {
            let featured = try await fetchGutendex(urlString: "https://gutendex.com/books/?sort=popular")
            if activeQuery.isEmpty {
                self.results = featured
                self.lastError = nil
            }
        } catch {
            if results.isEmpty {
                self.lastError = "精选书单加载暂不可用，可直接输入书名检索或使用下方网页搜索源。"
            }
        }
    }

    func search(query: String, store: SourceStore) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        activeQuery = trimmed

        if trimmed.isEmpty {
            hasLoadedFeatured = false
            results = []
            await loadFeaturedIfNeeded(store: store)
            return
        }

        isSearching = true
        lastError = nil
        defer { isSearching = false }

        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        let useGutenberg = store.enableGutenberg
        let useOpenLibrary = store.enableOpenLibrary
        let opdsSources = store.opdsSources.filter { $0.isEnabled }

        let aggregated = await withTaskGroup(of: [BookItem].self) { group in
            if useGutenberg {
                group.addTask {
                    (try? await self.fetchGutendex(urlString: "https://gutendex.com/books/?search=\(encoded)")) ?? []
                }
            }

            if useOpenLibrary {
                group.addTask {
                    (try? await self.fetchOpenLibrary(queryEncoded: encoded)) ?? []
                }
            }

            for source in opdsSources {
                group.addTask {
                    (try? await self.fetchOPDS(source: source, query: trimmed, queryEncoded: encoded)) ?? []
                }
            }

            var collected: [BookItem] = []
            for await chunk in group {
                collected.append(contentsOf: chunk)
            }
            return collected
        }

        // Preserve responsive UI if a newer query superseded this one
        guard activeQuery == trimmed else { return }

        if aggregated.isEmpty {
            results = []
            lastError = "内置开放书源未命中「\(trimmed)」，建议点击上方网页检索胶囊深度查找。"
        } else {
            // Sort items with direct downloadable links first
            results = aggregated.sorted { lhs, rhs in
                let lhsHas = lhs.primaryDownloadLink != nil
                let rhsHas = rhs.primaryDownloadLink != nil
                if lhsHas != rhsHas { return lhsHas && !rhsHas }
                return false
            }
        }
    }

    // MARK: - Gutendex (Project Gutenberg)

    private func fetchGutendex(urlString: String) async throws -> [BookItem] {
        guard let url = URL(string: urlString) else { return [] }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }

        struct GutendexResponse: Decodable {
            let results: [GutendexBook]
        }

        struct GutendexAuthor: Decodable {
            let name: String
            let birth_year: Int?
            let death_year: Int?
        }

        struct GutendexBook: Decodable {
            let id: Int
            let title: String
            let authors: [GutendexAuthor]
            let languages: [String]
            let download_count: Int
            let formats: [String: String]
            let summaries: [String]?
        }

        let decoded = try JSONDecoder().decode(GutendexResponse.self, from: data)
        return decoded.results.map { item in
            var links: [BookDownloadLink] = []

            let preferredKeys: [(String, BookFormatKind)] = [
                ("application/epub+zip", .epub),
                ("application/x-mobipocket-ebook", .mobi),
                ("text/plain; charset=utf-8", .txt),
                ("text/plain; charset=us-ascii", .txt),
                ("application/pdf", .pdf)
            ]

            for (mime, kind) in preferredKeys {
                if let str = item.formats[mime], let linkURL = URL(string: str) {
                    if !links.contains(where: { $0.format == kind }) {
                        links.append(BookDownloadLink(format: kind, url: linkURL))
                    }
                }
            }

            let coverURL = item.formats["image/jpeg"].flatMap { URL(string: $0) }
            let authorNames = item.authors.map { $0.name }.joined(separator: ", ")
            let summaryText = item.summaries?.first ?? "Project Gutenberg 公共领域开放电子书，支持 EPUB 直接下载导入苹果「图书」。"

            return BookItem(
                id: "gutenberg::\(item.id)",
                title: item.title,
                author: authorNames.isEmpty ? "佚名" : authorNames,
                summary: summaryText,
                coverURL: coverURL,
                links: links,
                sourceName: "Gutenberg",
                language: item.languages.first?.uppercased(),
                year: nil,
                popularityNote: item.download_count > 0 ? "\(item.download_count) 次下载" : nil
            )
        }
    }

    // MARK: - Open Library + Internet Archive

    private func fetchOpenLibrary(queryEncoded: String) async throws -> [BookItem] {
        guard let url = URL(string: "https://openlibrary.org/search.json?q=\(queryEncoded)&limit=24") else {
            return []
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }

        struct OLResponse: Decodable {
            let docs: [OLDoc]
        }

        struct OLDoc: Decodable {
            let key: String
            let title: String?
            let author_name: [String]?
            let first_publish_year: Int?
            let cover_i: Int?
            let ia: [String]?
            let public_scan_b: Bool?
            let ebook_access: String?
            let language: [String]?
        }

        let decoded = try JSONDecoder().decode(OLResponse.self, from: data)
        return decoded.docs.compactMap { doc in
            guard let title = doc.title, !title.isEmpty else { return nil }

            var links: [BookDownloadLink] = []
            let isPublic = (doc.public_scan_b == true) || (doc.ebook_access == "public")

            if isPublic, let iaId = doc.ia?.first, !iaId.isEmpty {
                let encodedId = iaId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? iaId
                if let epubURL = URL(string: "https://archive.org/download/\(encodedId)/\(encodedId).epub") {
                    links.append(BookDownloadLink(format: .epub, url: epubURL, label: "EPUB"))
                }
                if let pdfURL = URL(string: "https://archive.org/download/\(encodedId)/\(encodedId).pdf") {
                    links.append(BookDownloadLink(format: .pdf, url: pdfURL, label: "PDF"))
                }
            }

            if let workURL = URL(string: "https://openlibrary.org\(doc.key)") {
                links.append(BookDownloadLink(format: .web, url: workURL, label: "详情页"))
            }

            let coverURL = doc.cover_i.flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-M.jpg") }
            let authors = (doc.author_name ?? []).joined(separator: ", ")

            return BookItem(
                id: "openlibrary::\(doc.key)",
                title: title,
                author: authors.isEmpty ? "未知作者" : authors,
                summary: isPublic
                    ? "Open Library 开放馆藏资源，已关联 Internet Archive 公开电子书直链。"
                    : "Open Library 书目索引条目，可打开详情页借阅或通过网页搜索查找版本。",
                coverURL: coverURL,
                links: links,
                sourceName: "Open Library",
                language: doc.language?.first?.uppercased(),
                year: doc.first_publish_year.map { String($0) },
                popularityNote: nil
            )
        }
    }

    // MARK: - OPDS Feeds

    private func fetchOPDS(source: OPDSSourceItem, query: String, queryEncoded: String) async throws -> [BookItem] {
        let hasTemplate = source.searchTemplate.contains("{q}")
        let targetString = hasTemplate
            ? source.searchTemplate.replacingOccurrences(of: "{q}", with: queryEncoded)
            : source.feedURL

        guard let url = URL(string: targetString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return []
        }

        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }

        let parsed = OPDSParser.parse(data: data, baseURL: url, sourceName: source.name)
        if hasTemplate {
            return parsed
        }
        let lowerQuery = query.lowercased()
        return parsed.filter {
            $0.title.lowercased().contains(lowerQuery) || $0.author.lowercased().contains(lowerQuery)
        }
    }
}
