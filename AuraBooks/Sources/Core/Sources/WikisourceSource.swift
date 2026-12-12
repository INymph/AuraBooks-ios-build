import Foundation

// MARK: - 维基文库（中文公版古籍/小说，无需鉴权）

@MainActor
final class WikisourceSource {
    static let shared = WikisourceSource()

    private let host = "https://zh.wikisource.org"

    func search(_ query: String, page: Int = 1) async throws -> [BookItem] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let offset = max(0, (page - 1) * 20)
        let urlString = host + "/w/api.php?action=query&list=search&srsearch=" + q
            + "&srlimit=20&sroffset=\(offset)&srprop=snippet|size&format=json&formatversion=2"
        guard let url = URL(string: urlString) else { return [] }

        let json = try await SourceHTTP.shared.json(url: url)
        guard let root = json as? [String: Any],
              let queryBlock = root["query"] as? [String: Any],
              let hits = queryBlock["search"] as? [[String: Any]] else { return [] }

        return hits.compactMap { hit -> BookItem? in
            guard let title = hit["title"] as? String, !title.isEmpty else { return nil }
            let snippet = HTMLX.stripTags(hit["snippet"] as? String ?? "")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let pageURL = URL(string: host + "/wiki/" + (title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title))
            return BookItem(
                id: "ws::" + title,
                title: title,
                author: "维基文库",
                summary: snippet.isEmpty ? "维基文库 · 公版全文" : snippet,
                coverURL: nil,
                links: [BookDownloadLink(format: .txt,
                                         url: pageURL ?? URL(string: host)!,
                                         label: "合成 TXT")],
                sourceName: SourceKind.wikisource.displayName,
                language: "zh",
                year: nil,
                popularityNote: nil,
                origin: .wikisource(page: title)
            )
        }
    }

    /// 抓正文（若是目录页，递归抓子页面），拼成 TXT
    func buildText(page title: String) async throws -> DownloadPlan {
        var html = try await parseHTML(title)
        var body = extractBody(html)

        var chapters: [(String, String)] = []
        let subpages = chapterLinks(in: html, root: title)
        if body.count < 1200 && !subpages.isEmpty {
            chapters.reserveCapacity(subpages.count)
            for sub in subpages.prefix(80) {
                guard let chunk = try? await parseHTML(sub) else { continue }
                let text = extractBody(chunk)
                if text.count > 40 { chapters.append((sub, text)) }
            }
        }

        var out = title + "\n\n"
        if chapters.isEmpty {
            out += body
        } else {
            for (name, text) in chapters {
                out += "\n\n" + name + "\n\n" + text
            }
        }
        let cleaned = HTMLX.tidy(out)
        guard cleaned.count > 200 else {
            throw SourceError.parse("这一页正文太短，可能不是全文条目")
        }
        return DownloadPlan(action: .synthText(cleaned, suggestedName: title + ".txt"),
                            note: "维基文库 · 公版全文")
    }

    // MARK: 工具

    private func parseHTML(_ title: String) async throws -> String {
        let t = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? title
        let urlString = host + "/w/api.php?action=parse&page=" + t
            + "&prop=text&format=json&formatversion=2&disableeditsection=1&redirects=1"
        guard let url = URL(string: urlString) else { throw SourceError.parse("标题无效") }
        let json = try await SourceHTTP.shared.json(url: url)
        guard let root = json as? [String: Any],
              let parse = root["parse"] as? [String: Any],
              let text = parse["text"] as? String else {
            throw SourceError.parse("维基文库没有返回正文")
        }
        return text
    }

    private func extractBody(_ html: String) -> String {
        var s = html
        // 去掉导航/编辑区/脚注工具条
        for pattern in ["(?is)<style.*?</style>", "(?is)<sup[^>]*class=\"reference\".*?</sup>",
                        "(?is)<div[^>]*class=\"[^\"]*(navbox|printfooter|mw-editsection|ws-noexport)[^\"]*\".*?</div>",
                        "(?is)<table[^>]*class=\"[^\"]*(navbox|metadata)[^\"]*\".*?</table>"] {
            s = s.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: "(?is)<h([1-6])[^>]*>", with: "\n\n", options: .regularExpression)
        return HTMLX.tidy(HTMLX.stripTags(s))
    }

    private func chapterLinks(in html: String, root: String) -> [String] {
        let prefix = root + "/"
        var out: [String] = []
        var seen = Set<String>()
        for m in HTMLX.matches("href=\"(/wiki/[^\"]+)\"", in: html) where m.groups.count > 1 {
            let raw = m.groups[1]
            guard let decoded = raw.removingPercentEncoding else { continue }
            let title = decoded.replacingOccurrences(of: "/wiki/", with: "")
            guard title.hasPrefix(prefix) else { continue }
            let tail = String(title.dropFirst(prefix.count))
            guard !tail.contains("/"), tail.count <= 24, !tail.contains(":") else { continue }
            if seen.insert(title).inserted { out.append(title) }
        }
        return out
    }
}
