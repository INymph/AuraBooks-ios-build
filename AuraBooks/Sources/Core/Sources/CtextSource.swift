import Foundation

// MARK: - 中国哲学书电子化计划（ctext.org，公版古籍，无需鉴权）

@MainActor
final class CtextSource {
    static let shared = CtextSource()

    private let host = "https://api.ctext.org"

    func search(_ query: String, page: Int = 1) async throws -> [BookItem] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: host + "/searchtexts?title=" + q + "&page=" + String(max(0, page - 1))) else { return [] }
        let json = try await SourceHTTP.shared.json(url: url)
        guard let root = json as? [String: Any] else { return [] }

        // 兼容 "books" 与 "result.books" 两种返回
        let books: [[String: Any]] = {
            if let b = root["books"] as? [[String: Any]] { return b }
            if let r = root["result"] as? [String: Any], let b = r["books"] as? [[String: Any]] { return b }
            return []
        }()

        return books.compactMap { book -> BookItem? in
            guard let title = book["title"] as? String, !title.isEmpty else { return nil }
            let urn = (book["urn"] as? String) ?? (book["id"] as? String) ?? ""
            guard !urn.isEmpty else { return nil }
            let pageURL = URL(string: "https://ctext.org/" + (urn.replacingOccurrences(of: "ctp:", with: "")
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""))
            return BookItem(
                id: "ctext::" + urn,
                title: title,
                author: (book["edition"] as? String) ?? "中国哲学书电子化计划",
                summary: "ctext · 公版古籍全文",
                coverURL: nil,
                links: [BookDownloadLink(format: .txt,
                                         url: pageURL ?? URL(string: "https://ctext.org")!,
                                         label: "合成 TXT")],
                sourceName: SourceKind.ctext.displayName,
                language: "zh",
                year: nil,
                popularityNote: nil,
                origin: .ctext(urn: urn)
            )
        }
    }

    func buildText(urn: String) async throws -> DownloadPlan {
        let q = urn.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? urn
        guard let url = URL(string: host + "/gettext?urn=" + q) else {
            throw SourceError.parse("urn 无效")
        }
        let json = try await SourceHTTP.shared.json(url: url)
        guard let root = json as? [String: Any] else { throw SourceError.parse("ctext 没有返回正文") }

        let title = (root["title"] as? String) ?? urn
        var chunks: [String] = []

        // fulltext: [[id, "章节名", "正文"], ...] 或 [[id, "正文"], ...]
        if let rows = root["fulltext"] as? [[Any]] {
            for row in rows {
                let strings = row.compactMap { $0 as? String }
                guard !strings.isEmpty else { continue }
                if strings.count >= 3 {
                    let heading = strings[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    let body = strings[2]
                    chunks.append((heading.isEmpty ? "" : heading + "\n") + body)
                } else if strings.count == 2 {
                    chunks.append(strings[0] + "\n" + strings[1])
                } else {
                    chunks.append(strings.joined(separator: "\n"))
                }
            }
        }

        // 兜底：任意层级的字符串都收进来
        if chunks.isEmpty {
            chunks = Self.collectStrings(root).filter { $0.count > 30 }
        }

        let text = title + "\n\n" + chunks.joined(separator: "\n\n")
        let cleaned = HTMLX.tidy(HTMLX.stripTags(text))
        guard cleaned.count > 120 else { throw SourceError.parse("ctext 这一条没有可用正文") }
        return DownloadPlan(action: .synthText(cleaned, suggestedName: title + ".txt"),
                            note: "ctext · 公版古籍")
    }

    private static func collectStrings(_ any: Any, depth: Int = 0) -> [String] {
        guard depth < 6 else { return [] }
        if let s = any as? String { return [s] }
        if let arr = any as? [Any] { return arr.flatMap { collectStrings($0, depth: depth + 1) } }
        if let dict = any as? [String: Any] {
            return dict.flatMap { collectStrings($0.value, depth: depth + 1) }
        }
        return []
    }
}
