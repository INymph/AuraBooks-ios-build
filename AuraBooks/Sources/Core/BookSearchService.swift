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
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: config)
    }

    func loadFeaturedIfNeeded(store: SourceStore) async {
        guard !hasLoadedFeatured, results.isEmpty else { return }
        hasLoadedFeatured = true

        isSearching = true
        defer { isSearching = false }

        let useGutenberg = store.enableGutenberg
        let useIAZH = store.enableIAZH

        let featured = await withTaskGroup(of: [BookItem].self) { group in
            if useGutenberg {
                group.addTask {
                    (try? await self.fetchGutenbergOPDS(query: "l.zh", sourceLabel: "古登堡中文")) ?? []
                }
            }
            if useIAZH {
                group.addTask {
                    (try? await self.fetchInternetArchiveZH(query: nil)) ?? []
                }
            }
            var combined: [BookItem] = []
            for await chunk in group {
                combined.append(contentsOf: chunk)
            }
            return combined
        }

        guard activeQuery.isEmpty else { return }
        if featured.isEmpty {
            self.lastError = "精选书单加载暂不可用，可直接输入中文书名检索或点击上方网页搜索直达。"
        } else {
            self.results = featured
            self.lastError = nil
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
        let useIAZH = store.enableIAZH
        let useWikisource = store.enableWikisource
        let useGutenberg = store.enableGutenberg
        let useOpenLibrary = store.enableOpenLibrary
        let opdsSources = store.opdsSources.filter { $0.isEnabled }

        let aggregated = await withTaskGroup(of: [BookItem].self) { group in
            if useIAZH {
                group.addTask {
                    (try? await self.fetchInternetArchiveZH(query: trimmed)) ?? []
                }
            }

            if useWikisource {
                group.addTask {
                    (try? await self.fetchWikisourceZH(queryEncoded: encoded)) ?? []
                }
            }

            if useGutenberg {
                group.addTask {
                    (try? await self.fetchGutenbergOPDS(query: trimmed, sourceLabel: "古登堡")) ?? []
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

        guard activeQuery == trimmed else { return }

        if aggregated.isEmpty {
            results = []
            lastError = "内置开放书源未命中「\(trimmed)」，建议点击上方微信读书 / 起点 / 番茄 / 维基文库胶囊继续搜索。"
        } else {
            results = aggregated.sorted { lhs, rhs in
                let lhsRank = sortScore(lhs)
                let rhsRank = sortScore(rhs)
                return lhsRank > rhsRank
            }
        }
    }

    private func sortScore(_ item: BookItem) -> Int {
        var score = 0
        if item.wikisourceTitle != nil || item.primaryDownloadLink != nil { score += 4 }
        if item.archiveIdentifier != nil { score += 2 }
        if item.sourceName.contains("维基") || item.sourceName.contains("中文") { score += 2 }
        return score
    }

    // MARK: - 1. Internet Archive 中文公开馆藏

    private func fetchInternetArchiveZH(query: String?) async throws -> [BookItem] {
        let rawFilter: String
        if let query, !query.isEmpty {
            let escaped = query.replacingOccurrences(of: "\"", with: "")
            rawFilter = "(title:(\(escaped)) OR creator:(\(escaped))) AND mediatype:(texts) AND language:(chi)"
        } else {
            rawFilter = "mediatype:(texts) AND language:(chi)"
        }

        var components = URLComponents(string: "https://archive.org/advancedsearch.php")!
        components.queryItems = [
            URLQueryItem(name: "q", value: rawFilter),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "fl[]", value: "year"),
            URLQueryItem(name: "fl[]", value: "downloads"),
            URLQueryItem(name: "sort[]", value: "downloads desc"),
            URLQueryItem(name: "rows", value: "24"),
            URLQueryItem(name: "output", value: "json")
        ]

        guard let url = components.url else { return [] }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }

        struct IAResponse: Decodable {
            let response: IABody
        }
        struct IABody: Decodable {
            let docs: [IADoc]
        }
        struct IADoc: Decodable {
            let identifier: String
            let title: String?
            let creator: CreatorValue?
            let year: YearValue?
            let downloads: Int?
        }

        enum CreatorValue: Decodable {
            case single(String)
            case multiple([String])

            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let s = try? c.decode(String.self) { self = .single(s); return }
                if let a = try? c.decode([String].self) { self = .multiple(a); return }
                self = .single("")
            }

            var display: String {
                switch self {
                case .single(let s): return s
                case .multiple(let a): return a.joined(separator: ", ")
                }
            }
        }

        enum YearValue: Decodable {
            case str(String)
            case num(Int)

            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let s = try? c.decode(String.self) { self = .str(s); return }
                if let n = try? c.decode(Int.self) { self = .num(n); return }
                self = .str("")
            }

            var display: String? {
                switch self {
                case .str(let s): return s.isEmpty ? nil : s
                case .num(let n): return String(n)
                }
            }
        }

        let decoded = try JSONDecoder().decode(IAResponse.self, from: data)
        return decoded.response.docs.compactMap { doc in
            let title = (doc.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }

            let encodedId = doc.identifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? doc.identifier
            let coverURL = URL(string: "https://archive.org/services/img/\(encodedId)")
            let detailWeb = URL(string: "https://archive.org/details/\(encodedId)")

            var links: [BookDownloadLink] = []
            if let detailWeb {
                links.append(BookDownloadLink(format: .web, url: detailWeb, label: "档案页"))
            }

            let author = doc.creator?.display.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return BookItem(
                id: "ia_zh::\(doc.identifier)",
                title: title,
                author: author.isEmpty ? "Internet Archive" : author,
                summary: "来自 Internet Archive 中文公开数字图书馆，点开详情页可实时检测并下载可用的 EPUB / PDF / TXT 文件。",
                coverURL: coverURL,
                links: links,
                sourceName: "Archive 中文",
                language: "ZH",
                year: doc.year?.display,
                popularityNote: doc.downloads.map { "\($0) 次浏览" },
                archiveIdentifier: doc.identifier
            )
        }
    }

    static func fetchInternetArchiveFiles(identifier: String) async -> [BookDownloadLink] {
        let encodedId = identifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? identifier
        guard let url = URL(string: "https://archive.org/metadata/\(encodedId)/files") else { return [] }

        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return []
            }

            struct MetaFilesResponse: Decodable {
                let result: [MetaFile]?
            }
            struct MetaFile: Decodable {
                let name: String
                let size: String?
            }

            let decoded = try JSONDecoder().decode(MetaFilesResponse.self, from: data)
            let files = decoded.result ?? []

            var links: [BookDownloadLink] = []
            for file in files {
                let ext = (file.name as NSString).pathExtension.lowercased()
                guard ["epub", "pdf", "txt", "mobi", "azw3"].contains(ext) else { continue }
                // Skip auxiliary metadata text files
                if file.name.hasSuffix("_djvu.txt") || file.name.hasSuffix("_meta.txt") { continue }

                let encodedFile = file.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.name
                guard let dlURL = URL(string: "https://archive.org/download/\(encodedId)/\(encodedFile)") else { continue }

                let format = BookFormatKind.detect(fromFilenameOrType: ext)
                let sizeStr = file.size.flatMap { Int64($0) }.map {
                    ByteCountFormatter.string(fromByteCount: $0, countStyle: .file)
                }
                links.append(BookDownloadLink(format: format, url: dlURL, label: file.name, fileSizeLabel: sizeStr))
            }

            // Sort EPUB -> PDF -> TXT -> others
            return links.sorted { lhs, rhs in
                formatPriority(lhs.format) < formatPriority(rhs.format)
            }
        } catch {
            return []
        }
    }

    private static func formatPriority(_ fmt: BookFormatKind) -> Int {
        switch fmt {
        case .epub: return 0
        case .pdf: return 1
        case .txt: return 2
        case .mobi, .azw3: return 3
        default: return 4
        }
    }

    // MARK: - 2. 中文维基文库 (Wikisource Official API)

    private func fetchWikisourceZH(queryEncoded: String) async throws -> [BookItem] {
        guard let url = URL(
            string: "https://zh.wikisource.org/w/api.php?action=query&list=search&srsearch=\(queryEncoded)&srnamespace=0&srlimit=15&format=json"
        ) else {
            return []
        }

        var request = URLRequest(url: url)
        request.setValue("AuraBooks/1.2 (iOS Ebook Reader)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }

        struct WSResponse: Decodable {
            let query: WSQuery?
        }
        struct WSQuery: Decodable {
            let search: [WSSearchHit]
        }
        struct WSSearchHit: Decodable {
            let pageid: Int
            let title: String
            let snippet: String?
            let wordcount: Int?
        }

        let decoded = try JSONDecoder().decode(WSResponse.self, from: data)
        let hits = decoded.query?.search ?? []

        return hits.map { hit in
            let encodedTitle = hit.title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? hit.title
            var links: [BookDownloadLink] = []
            if let webURL = URL(string: "https://zh.wikisource.org/wiki/\(encodedTitle)") {
                links.append(BookDownloadLink(format: .web, url: webURL, label: "维基文库原页"))
            }

            let snippetClean = (hit.snippet ?? "")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            return BookItem(
                id: "wikisource::\(hit.pageid)",
                title: hit.title,
                author: "中文维基文库",
                summary: snippetClean.isEmpty
                    ? "中文维基文库公共领域全文条目，支持一键提取纯文本 TXT 存入书架直接阅读。"
                    : snippetClean,
                coverURL: nil,
                links: links,
                sourceName: "维基文库",
                language: "ZH",
                year: nil,
                popularityNote: hit.wordcount.map { "\($0) 字" },
                wikisourceTitle: hit.title
            )
        }
    }

    // MARK: - 3. Project Gutenberg Official OPDS (Direct & Fast)

    private func fetchGutenbergOPDS(query: String, sourceLabel: String) async throws -> [BookItem] {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "https://www.gutenberg.org/ebooks/search.opds/?query=\(encoded)") else {
            return []
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }
        return OPDSParser.parse(data: data, baseURL: url, sourceName: sourceLabel)
    }

    // MARK: - 4. Open Library

    private func fetchOpenLibrary(queryEncoded: String) async throws -> [BookItem] {
        guard let url = URL(string: "https://openlibrary.org/search.json?q=\(queryEncoded)&limit=18") else {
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
            var iaIdForMeta: String?

            if isPublic, let iaId = doc.ia?.first, !iaId.isEmpty {
                iaIdForMeta = iaId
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
                    ? "Open Library 开放馆藏资源，支持公开电子书下载。"
                    : "Open Library 书目索引条目，可打开详情页浏览。",
                coverURL: coverURL,
                links: links,
                sourceName: "Open Library",
                language: doc.language?.first?.uppercased(),
                year: doc.first_publish_year.map { String($0) },
                popularityNote: nil,
                archiveIdentifier: iaIdForMeta
            )
        }
    }

    // MARK: - 5. Custom OPDS Feeds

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
