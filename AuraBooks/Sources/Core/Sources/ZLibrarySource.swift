import Foundation

// MARK: - Z-Library（个人域名 + 登录 cookie）

@MainActor
final class ZLibrarySource {
    static let shared = ZLibrarySource()

    var domain: String {
        get { UserDefaults.standard.string(forKey: "aura_zl_domain") ?? "" }
        set {
            var v = newValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if v.hasPrefix("https://") { v = String(v.dropFirst(8)) }
            if v.hasPrefix("http://") { v = String(v.dropFirst(7)) }
            while v.hasSuffix("/") { v.removeLast() }
            UserDefaults.standard.set(v, forKey: "aura_zl_domain")
        }
    }

    var cookie: String {
        get { UserDefaults.standard.string(forKey: "aura_zl_cookie") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aura_zl_cookie") }
    }

    var isReady: Bool { !domain.isEmpty }

    var baseURL: URL? {
        domain.isEmpty ? nil : URL(string: "https://" + domain)
    }

    private var headers: [String: String] {
        var h: [String: String] = [:]
        if !cookie.isEmpty { h["Cookie"] = cookie }
        if let b = baseURL { h["Referer"] = b.absoluteString + "/" }
        return h
    }

    // MARK: 搜索

    func search(_ query: String, page: Int = 1) async throws -> [BookItem] {
        guard let base = baseURL else {
            throw SourceError.needCredential("先在「设置 → 书源」里填写 Z-Library 个人域名")
        }
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let url = base.appendingPathComponent("/s/" + q)
        let body = try await SourceHTTP.shared.text(url: url, cookie: cookie, referer: base.absoluteString + "/")

        if SourceHTTP.isChallenge(body: body, status: 200) {
            throw SourceError.challenge
        }
        if body.localizedCaseInsensitiveContains("sign in") &&
            body.localizedCaseInsensitiveContains("password") &&
            !body.localizedCaseInsensitiveContains("z-bookcard") {
            throw SourceError.needCredential("Z-Library 需要登录：把浏览器里的 Cookie 复制到设置")
        }

        // 1) 自定义元素 <z-bookcard ...>
        var items: [BookItem] = []
        let cards = HTMLX.matches("<z-bookcard\\s([^>]{0,2000}?)>", in: body)
        for card in cards {
            let attrs = Self.attributes(card.groups.count > 1 ? card.groups[1] : "")
            let href = attrs["href"] ?? attrs["data-href"] ?? ""
            guard href.contains("/book/") else { continue }
            let title = Self.clean(attrs["title"] ?? attrs["data-title"] ?? "")
            guard !title.isEmpty else { continue }
            items.append(makeItem(title: title,
                                  author: Self.clean(attrs["author"] ?? ""),
                                  year: Self.clean(attrs["year"] ?? ""),
                                  language: Self.clean(attrs["language"] ?? ""),
                                  ext: Self.clean(attrs["extension"] ?? ""),
                                  size: Self.clean(attrs["filesize"] ?? ""),
                                  bookPath: href,
                                  base: base))
        }
        if !items.isEmpty { return items }

        // 2) 兜底：普通锚点
        let anchors = HTMLX.matches("href=\"((?:https?://[^\"]+)?/book/[^\"]+)\"[^>]*>([^<]{2,160})<", in: body)
        var seen = Set<String>()
        for a in anchors {
            let href = a.groups.count > 1 ? a.groups[1] : ""
            let title = Self.clean(a.groups.count > 1 ? a.groups[2] : "")
            guard !href.isEmpty, !title.isEmpty, !seen.contains(href) else { continue }
            seen.insert(href)
            items.append(makeItem(title: title, author: "", year: "", language: "", ext: "",
                                  size: "", bookPath: href, base: base))
        }

        if items.isEmpty {
            throw SourceError.parse("没有解析到结果：域名可能被拦，或 cookie 已过期")
        }
        return items
    }

    // MARK: 解析下载

    func resolveDownload(bookPath: String) async throws -> DownloadPlan {
        guard let base = baseURL else {
            throw SourceError.needCredential("先在设置里填写 Z-Library 个人域名")
        }
        let detailURL = Self.absolute(bookPath, base: base)
        let detail = try await SourceHTTP.shared.text(url: detailURL, cookie: cookie,
                                                      referer: base.absoluteString + "/")
        if SourceHTTP.isChallenge(body: detail, status: 200) { throw SourceError.challenge }

        // 详情页里通常有 /dl/<id>/<hash> 形式的按钮
        var hops: [URL] = HTMLX.matches("href=\"((?:https?://[^\"]+)?/dl/[^\"]+)\"", in: detail)
            .compactMap { $0.groups.count > 1 ? Self.absolute($0.groups[1], base: base) : nil }
        if hops.isEmpty {
            hops = HTMLX.matches("href=\"([^\"]*\\/dl\\/[^\"]+)\"", in: detail)
                .compactMap { $0.groups.count > 1 ? Self.absolute($0.groups[1], base: base) : nil }
        }

        for hop in hops.prefix(3) {
            let page = try await SourceHTTP.shared.text(url: hop, cookie: cookie,
                                                        referer: detailURL.absoluteString)
            // 直接给文件
            if let direct = Self.fileURL(in: page, base: base) {
                return DownloadPlan(action: .remote(direct, headers), note: "Z-Library 直链")
            }
            // 再跳一层（倒计时页）
            let next = HTMLX.matches("href=\"((?:https?://[^\"]+)?\\/(?:dl|download)\\/[^\"]+)\"", in: page)
                .compactMap { $0.groups.count > 1 ? Self.absolute($0.groups[1], base: base) : nil }
            for n in next.prefix(2) where n != hop {
                let p2 = try await SourceHTTP.shared.text(url: n, cookie: cookie, referer: hop.absoluteString)
                if let direct = Self.fileURL(in: p2, base: base) {
                    return DownloadPlan(action: .remote(direct, headers), note: "Z-Library 直链")
                }
            }
        }

        // 最后兜底：直接把详情页当下载源（部分镜像支持 /dl 前先 HEAD）
        return DownloadPlan(action: .remote(detailURL, headers), note: "走详情页直下，可能失败")
    }

    // MARK: 工具

    private func makeItem(title: String, author: String, year: String, language: String,
                          ext: String, size: String, bookPath: String, base: URL) -> BookItem {
        let format = BookFormatKind.detect(fromFilenameOrType: ext.isEmpty ? "epub" : ext)
        let url = Self.absolute(bookPath, base: base)
        var bits: [String] = ["Z-Library"]
        if !language.isEmpty { bits.append(language) }
        if !size.isEmpty { bits.append(size) }
        return BookItem(
            id: "zl::" + bookPath,
            title: title,
            author: author.isEmpty ? "未知作者" : author,
            summary: bits.joined(separator: " · "),
            coverURL: nil,
            links: [BookDownloadLink(format: format, url: url, label: "App 内下载")],
            sourceName: SourceKind.zlibrary.displayName,
            language: language.isEmpty ? nil : language,
            year: year.isEmpty ? nil : year,
            popularityNote: size.isEmpty ? nil : size,
            origin: .zlibrary(bookPath: bookPath)
        )
    }

    static func absolute(_ raw: String, base: URL) -> URL {
        if raw.hasPrefix("http") { return URL(string: raw) ?? base }
        if raw.hasPrefix("/") { return URL(string: base.absoluteString + raw) ?? base }
        return URL(string: base.absoluteString + "/" + raw) ?? base
    }

    private static func fileURL(in html: String, base: URL) -> URL? {
        // 形如 https://downloads.z-lib.../file.epub 或 /dl/.../xxx.epub
        let patterns = [
            "href=\"(https?://[^\"]+\\.(?:epub|pdf|mobi|azw3|fb2|djvu|txt))\"",
            "href=\"([^\"]*\\/(?:dl|download)\\/[^\"]+\\.(?:epub|pdf|mobi|azw3|fb2|djvu|txt))\""
        ]
        for p in patterns {
            if let m = HTMLX.matches(p, in: html).first, m.groups.count > 1 {
                return absolute(m.groups[1], base: base)
            }
        }
        return nil
    }

    static func attributes(_ raw: String) -> [String: String] {
        var out: [String: String] = [:]
        for quote in ["\"", "'"] {
            let pattern = "([a-zA-Z_:][\\w:\\-]*)\\s*=\\s*" + quote + "([^" + quote + "]*)" + quote
            for m in HTMLX.matches(pattern, in: raw) where m.groups.count > 2 {
                out[m.groups[1].lowercased()] = m.groups[2]
            }
        }
        return out
    }

    static func clean(_ s: String) -> String {
        HTMLX.decodeEntities(s)
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
