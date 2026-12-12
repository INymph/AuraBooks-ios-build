import Foundation

// MARK: - 中文小说站点（笔趣阁类，抓 HTML 合成 TXT）

struct NovelSite: Identifiable, Hashable {
    let id: String
    let name: String
    let host: String          // 如 https://www.bqg128.com
    let searchPath: String    // 含 {q}
    let encoding: String      // utf-8 / gbk

    static let presets: [NovelSite] = [
        NovelSite(id: "bqg128", name: "笔趣阁 128", host: "https://www.bqg128.com",
                  searchPath: "/search.php?q={q}", encoding: "gbk"),
        NovelSite(id: "zwdu", name: "顶点小说", host: "https://www.zwdu.com",
                  searchPath: "/modules/article/search.php?searchkey={q}", encoding: "gbk"),
        NovelSite(id: "69shuba", name: "69书吧", host: "https://www.69shuba.com",
                  searchPath: "/modules/article/search.php?searchkey={q}", encoding: "gbk"),
        NovelSite(id: "ixdzs", name: "爱下电子书", host: "https://ixdzs8.com",
                  searchPath: "/novel/search?q={q}", encoding: "utf-8")
    ]
}

@MainActor
final class NovelSiteSource {
    static let shared = NovelSiteSource()

    var enabledSites: [NovelSite] {
        let ids = UserDefaults.standard.stringArray(forKey: "aura_novel_sites_on") ?? ["bqg128"]
        return NovelSite.presets.filter { ids.contains($0.id) }
    }

    func setEnabled(_ id: String, on: Bool) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: "aura_novel_sites_on") ?? ["bqg128"])
        if on { ids.insert(id) } else { ids.remove(id) }
        UserDefaults.standard.set(Array(ids), forKey: "aura_novel_sites_on")
    }

    nonisolated var customCookie: String {
        get { UserDefaults.standard.string(forKey: "aura_novel_cookie") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aura_novel_cookie") }
    }

    // MARK: 搜索

    func search(_ query: String, site: NovelSite, page: Int = 1) async throws -> [BookItem] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query
        let path = site.searchPath.replacingOccurrences(of: "{q}", with: q)
        guard let url = URL(string: site.host + path) else { return [] }

        var html = try await fetch(url: url, site: site)
        if let jump = Self.jumpTarget(in: html, base: url) {
            html = (try? await fetch(url: jump, site: site)) ?? html
        }
        if SourceHTTP.isChallenge(body: html, status: 200) {
            throw SourceError.challenge
        }

        var items: [BookItem] = []
        var seen = Set<String>()
        // 结果行通常是 <a href="/book/123/">书名</a> 或 <a href="/123_456/">书名</a>
        for m in HTMLX.matches("href=\"(/(?:book/)?\\d+(?:_\\d+)?/?)\"[^>]*>([^<]{2,80})<", in: html) where m.groups.count > 2 {
            let href = m.groups[1]
            let title = HTMLX.decodeEntities(m.groups[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard title.count >= 2, !seen.contains(href) else { continue }
            guard let bookURL = URL(string: site.host + href) else { continue }
            seen.insert(href)
            items.append(BookItem(
                id: "novel::\(site.id)::\(href)",
                title: title,
                author: site.name,
                summary: "\(site.name) · 抓取后合成 TXT",
                coverURL: nil,
                links: [BookDownloadLink(format: .txt, url: bookURL, label: "合成 TXT")],
                sourceName: SourceKind.novel.displayName,
                language: "zh",
                year: nil,
                popularityNote: nil,
                origin: .novelSite(host: site.host, bookPath: href)
            ))
        }
        if items.isEmpty {
            if html.localizedCaseInsensitiveContains("Just a moment") {
                throw SourceError.challenge
            }
            throw SourceError.parse("\(site.name) 没解析到结果（可能被拦或改版）")
        }
        return items
    }

    // MARK: 合成 TXT

    func buildText(host: String, bookPath: String) async throws -> DownloadPlan {
        guard let site = NovelSite.presets.first(where: { $0.host == host }) else {
            throw SourceError.parse("未知站点")
        }
        guard let bookURL = URL(string: host + bookPath) else { throw SourceError.parse("书目地址无效") }
        var index = try await fetch(url: bookURL, site: site)
        if let jump = Self.jumpTarget(in: index, base: bookURL) {
            index = (try? await fetch(url: jump, site: site)) ?? index
        }
        if SourceHTTP.isChallenge(body: index, status: 200) { throw SourceError.challenge }

        let title = HTMLX.first("<h1[^>]*>([^<]{2,60})</h1>", in: index)?.last.map(HTMLX.decodeEntities) ?? "novel"

        // 章节链接：同目录下 123.html / 123_456.html
        var chapters: [URL] = []
        var seen = Set<String>()
        for m in HTMLX.matches("href=\"([^\"#]+\\.html)\"[^>]*>([^<]{1,60})<", in: index) where m.groups.count > 2 {
            let href = m.groups[1]
            guard let u = URL(string: href, relativeTo: bookURL)?.absoluteURL else { continue }
            guard u.absoluteString.hasPrefix(host) else { continue }
            let label = m.groups[2]
            if label.contains("下一页") || label.contains("目录") { continue }
            if seen.insert(u.absoluteString).inserted { chapters.append(u) }
        }
        guard chapters.count >= 3 else {
            throw SourceError.parse("没找到章节列表（可能被拦或改版）")
        }

        let limit = min(chapters.count, 400)
        var texts = Array<String?>(repeating: nil, count: limit)

        // 并发抓，最多 6 路
        await withTaskGroup(of: (Int, String?).self) { group in
            var next = 0
            let width = 6
            func addTask() {
                guard next < limit else { return }
                let i = next
                let url = chapters[i]
                next += 1
                group.addTask { [weak self] in
                    guard let self else { return (i, nil) }
                    let html = try? await self.fetch(url: url, site: site)
                    guard let html else { return (i, nil) }
                    return (i, Self.extractChapter(html))
                }
            }
            for _ in 0..<width { addTask() }
            for await (i, text) in group {
                texts[i] = text
                addTask()
            }
        }

        let body = texts.enumerated().compactMap { idx, t -> String? in
            guard let t, t.count > 20 else { return nil }
            return "第 \(idx + 1) 节\n\n" + t
        }.joined(separator: "\n\n")

        guard body.count > 300 else { throw SourceError.parse("正文抓取失败") }
        let out = HTMLX.tidy(title + "\n\n" + body)
        return DownloadPlan(action: .synthText(out, suggestedName: title.trimmingCharacters(in: .whitespaces) + ".txt"),
                            note: "\(site.name) · \(limit) 节")
    }

    // MARK: 工具

    nonisolated private func fetch(url: URL, site: NovelSite) async throws -> String {
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue(site.host + "/", forHTTPHeaderField: "Referer")
        var cookie = customCookie
        if let stored = HTTPCookieStorage.shared.cookies(for: url), !stored.isEmpty {
            let auto = stored.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            cookie = cookie.isEmpty ? auto : cookie + "; " + auto
        }
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw SourceError.http(http.statusCode)
        }
        if site.encoding.lowercased() == "gbk" {
            let gbk = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
            return String(data: data, encoding: String.Encoding(rawValue: gbk)) ?? String(decoding: data, as: UTF8.self)
        }
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated private static func jumpTarget(in html: String, base: URL) -> URL? {
        guard html.count < 3000 else { return nil }
        let patterns = [
            "location\\.(?:href|replace)\\(['\"]([^'\"]+)['\"]\\)",
            "window\\.location\\s*=\\s*['\"]([^'\"]+)['\"]"
        ]
        for p in patterns {
            if let m = HTMLX.matches(p, in: html).first, m.groups.count > 1,
               let u = URL(string: m.groups[1], relativeTo: base)?.absoluteURL {
                return u
            }
        }
        return nil
    }

    nonisolated private static func extractChapter(_ html: String) -> String? {
        for pattern in ["(?is)<div[^>]+id=\"content\"[^>]*>(.*?)</div>",
                        "(?is)<div[^>]+class=\"[^\"]*content[^\"]*\"[^>]*>(.*?)</div>",
                        "(?is)<article[^>]*>(.*?)</article>"] {
            if let m = HTMLX.matches(pattern, in: html).first, m.groups.count > 1 {
                let text = HTMLX.tidy(HTMLX.stripTags(m.groups[1]))
                if text.count > 40 { return text }
            }
        }
        return nil
    }
}
