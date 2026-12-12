import Foundation

// MARK: - 安娜的档案（Anna's Archive）

@MainActor
final class AnnasSource {
    static let shared = AnnasSource()

    private let mirrors = ["https://annas-archive.gl", "https://annas-archive.gd", "https://annas-archive.pk"]

    var mirrorBase: String {
        let saved = UserDefaults.standard.string(forKey: "aura_annas_mirror") ?? ""
        return mirrors.contains(saved) ? saved : mirrors[0]
    }

    var accountKey: String {
        get { UserDefaults.standard.string(forKey: "aura_annas_key") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aura_annas_key") }
    }

    var cookieHeader: String {
        get { UserDefaults.standard.string(forKey: "aura_annas_cookie") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aura_annas_cookie") }
    }

    var hasSession: Bool { !cookieHeader.isEmpty }

    // MARK: 登录

    @discardableResult
    func login(key: String) async throws -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SourceError.needCredential("请先填写会员密钥") }

        let (data, resp) = try await SourceHTTP.shared.postForm(
            url: URL(string: mirrorBase + "/account/")!,
            fields: ["key": trimmed]
        )

        if let http = resp, http.statusCode >= 400 {
            if SourceHTTP.isChallenge(body: String(data: data, encoding: .utf8) ?? "", status: http.statusCode) {
                throw SourceError.challenge
            }
            throw SourceError.http(http.statusCode)
        }

        // 收集 aa_* cookie
        var pairs: [String] = []
        if let http = resp {
            let headers = http.allHeaderFields
            for (rawKey, rawValue) in headers {
                let name = String(describing: rawKey)
                guard name.localizedCaseInsensitiveContains("set-cookie") else { continue }
                let value = String(describing: rawValue)
                for part in value.components(separatedBy: ",") {
                    let piece = part.split(separator: ";").first.map(String.init) ?? ""
                    if piece.hasPrefix("aa_") { pairs.append(piece) }
                }
            }
        }
        // URLSession 正常会把 cookie 存进共享存储，这里再兜一次
        if let stored = HTTPCookieStorage.shared.cookies {
            for c in stored where c.name.hasPrefix("aa_") {
                let pair = "\(c.name)=\(c.value)"
                if !pairs.contains(pair) { pairs.append(pair) }
            }
        }

        guard !pairs.isEmpty else {
            throw SourceError.needCredential("密钥无效，或该镜像要求先过人机校验")
        }
        let header = pairs.joined(separator: "; ")
        cookieHeader = header
        accountKey = trimmed
        return header
    }

    func logout() {
        cookieHeader = ""
        accountKey = ""
    }

    // MARK: 搜索

    func search(_ query: String, page: Int = 1) async throws -> [BookItem] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let urlString = mirrorBase + "/search?q=" + q + (page > 1 ? "&page=\(page)" : "")
        guard let url = URL(string: urlString) else { return [] }

        let body = try await fetchPage(url: url)
        if SourceHTTP.isChallenge(body: body, status: 200) { throw SourceError.challenge }

        let hits = HTMLX.matches("href=\"(/md5/[a-f0-9]{32})\"[^>]*>(.{0,400}?)</a>", in: body)
        guard !hits.isEmpty else {
            if body.localizedCaseInsensitiveContains("No results") { return [] }
            throw SourceError.parse("搜索结果为空或页面结构已变化")
        }

        var items: [BookItem] = []
        var seen = Set<String>()
        for hit in hits {
            let href = hit.groups.count > 1 ? hit.groups[1] : ""
            let md5 = href.replacingOccurrences(of: "/md5/", with: "")
            guard md5.count == 32, !seen.contains(md5) else { continue }
            seen.insert(md5)

            let rawTitle = HTMLX.stripTags(hit.groups.count > 1 ? hit.groups[2] : "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTitle.isEmpty else { continue }

            // 标题后的一段窗口里找作者/出版社/格式
            let anchorEnd = (body as NSString).range(of: href).location
            let window: String = {
                guard anchorEnd != NSNotFound else { return "" }
                let start = min(anchorEnd, (body as NSString).length)
                let len = min(1600, (body as NSString).length - start)
                return (body as NSString).substring(with: NSRange(location: start, length: len))
            }()

            let author = Self.pick(window, after: "icon-[mdi--user-edit]")
            let publisher = Self.pick(window, after: "mdi--company")
            let meta = HTMLX.matches("leading-\\[1\\.2\\]\">([^<]{2,160})<", in: window).first?.groups.last ?? ""

            let format = BookFormatKind.detect(fromFilenameOrType: meta)
            let links = [BookDownloadLink(format: format.isDirectDownloadable ? format : .epub,
                                          url: URL(string: mirrorBase + href) ?? URL(string: mirrorBase)!,
                                          label: "App 内下载")]

            items.append(BookItem(
                id: "annas::\(md5)",
                title: rawTitle,
                author: author.isEmpty ? "未知作者" : author,
                summary: publisher.isEmpty ? "安娜的档案 · \(meta)" : "\(publisher) · \(meta)",
                coverURL: nil,
                links: links,
                sourceName: SourceKind.annas.displayName,
                language: nil,
                year: Self.firstMatch("[12][0-9]{3}", in: meta),
                popularityNote: nil,
                origin: .annas(md5: md5)
            ))
        }
        return items
    }

    // MARK: 解析下载地址

    func resolveDownload(md5: String) async throws -> DownloadPlan {
        // 1. 有密钥走官方快速直链
        if !accountKey.isEmpty {
            let urlString = mirrorBase + "/dyn/api/fast_download.json?md5=\(md5)&key=" + (accountKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
            if let url = URL(string: urlString),
               let json = try? await SourceHTTP.shared.json(url: url, cookie: cookieHeader) as? [String: Any] {
                if let direct = json["download_url"] as? String,
                   let fileURL = URL(string: direct.replacingOccurrences(of: "\\/", with: "/")) {
                    return DownloadPlan(action: .remote(fileURL, [:]), note: "官方直链")
                }
                if let err = json["error"] as? String, !err.isEmpty {
                    // 落到免费线路
                    _ = err
                }
            }
        }

        // 2. 免费线路：慢速下载页
        let slowURL = URL(string: mirrorBase + "/slow_download/\(md5)/0/0")!
        let body = try await fetchPage(url: slowURL)
        if SourceHTTP.isChallenge(body: body, status: 200) { throw SourceError.challenge }

        // 页面里通常给出计数与一个「继续」链接，抓第一个可下载地址
        let candidates = HTMLX.matches("href=\"(https?://[^\"]+\\.(?:epub|pdf|mobi|azw3|txt|fb2|djvu))\"", in: body)
            .compactMap { $0.groups.count > 1 ? URL(string: $0.groups[1]) : nil }
        if let first = candidates.first {
            return DownloadPlan(action: .remote(first, [:]), note: "免费线路")
        }

        let hops = HTMLX.matches("href=\"(/slow_download/[^\"]+)\"", in: body)
            .compactMap { $0.groups.count > 1 ? URL(string: mirrorBase + $0.groups[1]) : nil }
        for hop in hops.prefix(3) {
            let inner = try await fetchPage(url: hop)
            let found = HTMLX.matches("href=\"(https?://[^\"]+\\.(?:epub|pdf|mobi|azw3|txt|fb2|djvu))\"", in: inner)
                .compactMap { $0.groups.count > 1 ? URL(string: $0.groups[1]) : nil }
            if let first = found.first {
                return DownloadPlan(action: .remote(first, [:]), note: "免费线路")
            }
        }

        throw SourceError.parse("没有拿到可直接下载的地址，可能需要在设置里填入会员密钥，或先过人机校验")
    }

    // MARK: 工具

    private func fetchPage(url: URL) async throws -> String {
        do {
            return try await SourceHTTP.shared.text(url: url, cookie: cookieHeader)
        } catch SourceError.http(let code) where code == 403 || code == 503 || code == 429 {
            throw SourceError.challenge
        }
    }

    private static func pick(_ window: String, after marker: String) -> String {
        guard let r = window.range(of: marker) else { return "" }
        let tail = String(window[r.upperBound...]).prefix(260)
        let stripped = HTMLX.stripTags(String(tail))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        return String(stripped.prefix(48))
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        HTMLX.first(pattern, in: text)?.last
    }
}
