import Foundation

// MARK: - 规则驱动的网页书源引擎

@MainActor
final class WebRuleSource {
    static let shared = WebRuleSource()

    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 25
        cfg.httpCookieStorage = .shared
        cfg.httpShouldSetCookies = true
        session = URLSession(configuration: cfg)
    }

    // MARK: 开关与 cookie

    func isEnabled(_ rule: WebRule) -> Bool {
        if let v = UserDefaults.standard.object(forKey: "aura_rule_\(rule.id)") as? Bool { return v }
        return rule.defaultOn
    }

    func setEnabled(_ rule: WebRule, on: Bool) {
        UserDefaults.standard.set(on, forKey: "aura_rule_\(rule.id)")
    }

    func cookie(_ rule: WebRule) -> String {
        guard !rule.cookieKey.isEmpty else { return "" }
        return UserDefaults.standard.string(forKey: rule.cookieKey) ?? ""
    }

    func setCookie(_ rule: WebRule, _ value: String) {
        guard !rule.cookieKey.isEmpty else { return }
        UserDefaults.standard.set(value, forKey: rule.cookieKey)
    }

    var activeRules: [WebRule] { WebRuleCatalog.all.filter { isEnabled($0) } }

    // MARK: 搜索

    func search(_ query: String, rule: WebRule, page: Int = 1) async throws -> [BookItem] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        var urlString = rule.searchURL
            .replacingOccurrences(of: "{q}", with: q)
            .replacingOccurrences(of: "{page}", with: "\(page)")
        if page > 1 && !rule.searchURL.contains("{page}") {
            urlString += (urlString.contains("?") ? "&" : "?") + "page=\(page)"
        }
        guard let url = URL(string: urlString) else { throw SourceError.parse("搜索地址不合法") }
        let html = try await fetch(url, rule: rule)
        if SourceHTTP.isChallenge(body: html, status: 200) { throw SourceError.challenge }

        var items: [BookItem] = []
        var seen = Set<String>()
        for m in HTMLX.matches(rule.itemPattern, in: html) where m.groups.count > 2 {
            guard let abs = URL(string: m.groups[1], relativeTo: url)?.absoluteURL else { continue }
            let title = HTMLX.tidy(HTMLX.decodeEntities(m.groups[2]))
            guard title.count >= 2, seen.insert(abs.absoluteString).inserted else { continue }
            var author = ""
            if let ap = rule.authorPattern,
               let am = HTMLX.matches(ap, in: m.groups[0]).first, am.groups.count > 1 {
                author = HTMLX.tidy(HTMLX.decodeEntities(am.groups[1]))
            }
            items.append(BookItem(
                id: "\(rule.id):\(abs.absoluteString)",
                title: title,
                author: author,
                summary: rule.note,
                coverURL: nil,
                links: [],
                sourceName: rule.name,
                language: rule.needsChinaNetwork ? "zh" : "en",
                year: nil,
                popularityNote: rule.group,
                origin: .webRule(ruleID: rule.id, bookURL: abs.absoluteString)
            ))
            if items.count >= 40 { break }
        }
        if items.isEmpty { throw SourceError.parse("没找到结果（可能被拦或规则已失效）") }
        return items
    }

    // MARK: 整本抓取 → TXT

    func buildText(rule: WebRule, bookURL: String, limit: Int = 400) async throws -> DownloadPlan {
        guard let url = URL(string: bookURL) else { throw SourceError.parse("书籍地址不合法") }
        let index = try await fetch(url, rule: rule)
        if SourceHTTP.isChallenge(body: index, status: 200) { throw SourceError.challenge }

        let title = HTMLX.first("<h1[^>]*>([^<]{1,60})</h1>", in: index)
            .flatMap { $0.count > 1 ? $0[1] : nil }
            .map { HTMLX.tidy(HTMLX.decodeEntities($0)) } ?? "book"

        var chapters: [URL] = []
        var seen = Set<String>()
        for m in HTMLX.matches(rule.tocPattern, in: index) where m.groups.count > 1 {
            guard let u = URL(string: m.groups[1], relativeTo: url)?.absoluteURL else { continue }
            guard u.absoluteString.contains(rule.base) else { continue }
            if seen.insert(u.absoluteString).inserted { chapters.append(u) }
        }
        guard chapters.count >= 2 else { throw SourceError.parse("没找到章节列表（规则可能失效）") }

        let cap = min(chapters.count, limit)
        var texts = [String?](repeating: nil, count: cap)

        await withTaskGroup(of: (Int, String?).self) { group in
            var next = 0
            func add() {
                guard next < cap else { return }
                let i = next
                let target = chapters[i]
                next += 1
                group.addTask { [weak self] in
                    guard let self else { return (i, nil) }
                    let html = try? await self.fetch(target, rule: rule)
                    guard let html else { return (i, nil) }
                    return (i, Self.extractContent(html, rule: rule))
                }
            }
            for _ in 0..<6 { add() }
            for await (i, text) in group {
                texts[i] = text
                add()
            }
        }

        let body = texts.enumerated().compactMap { idx, t -> String? in
            guard let t, t.count > 20 else { return nil }
            return "第 \(idx + 1) 节\n\n" + t
        }.joined(separator: "\n\n")
        guard body.count > 200 else { throw SourceError.parse("正文抓取失败（可能被拦）") }

        let out = HTMLX.tidy(title + "\n\n" + body)
        return DownloadPlan(
            action: .synthText(out, suggestedName: title.replacingOccurrences(of: "/", with: "-") + ".txt"),
            note: "\(rule.name) · \(cap) 节"
        )
    }

    // MARK: 内部

    func fetch(_ url: URL, rule: WebRule) async throws -> String {
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9,en;q=0.6", forHTTPHeaderField: "Accept-Language")
        req.setValue(rule.base + "/", forHTTPHeaderField: "Referer")

        var cookie = cookie(rule)
        if let stored = HTTPCookieStorage.shared.cookies(for: url), !stored.isEmpty {
            let auto = stored.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            cookie = cookie.isEmpty ? auto : cookie + "; " + auto
        }
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }

        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            if http.statusCode == 403 || http.statusCode == 503 { throw SourceError.challenge }
            throw SourceError.http(http.statusCode)
        }
        if rule.charset.lowercased() == "gbk" {
            let gbk = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
            return String(data: data, encoding: String.Encoding(rawValue: gbk)) ?? String(decoding: data, as: UTF8.self)
        }
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated static func extractContent(_ html: String, rule: WebRule) -> String? {
        guard let m = HTMLX.matches(rule.contentPattern, in: html).first, m.groups.count > 1 else { return nil }
        let text = HTMLX.tidy(HTMLX.stripTags(m.groups[1]))
        return text.count > 20 ? text : nil
    }
}
