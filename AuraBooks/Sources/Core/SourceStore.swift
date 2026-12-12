import Foundation
import SwiftUI

@MainActor
final class SourceStore: ObservableObject {
    static let shared = SourceStore()

    @AppStorage("aura_enable_ia_zh") var enableIAZH: Bool = true
    @AppStorage("aura_enable_wikisource") var enableWikisource: Bool = true
    @AppStorage("aura_enable_gutenberg") var enableGutenberg: Bool = true
    @AppStorage("aura_enable_openlibrary") var enableOpenLibrary: Bool = true
    @AppStorage("aura_glass_theme") var themeRaw: String = GlassAuraTheme.cyanFrost.rawValue

    @Published var webEngines: [WebSearchEngineItem] = [] {
        didSet { persistWebEngines() }
    }

    @Published var opdsSources: [OPDSSourceItem] = [] {
        didSet { persistOPDSSources() }
    }

    private let legacyWebEnginesKey = "aura_web_engines_v1"
    private let webEnginesKey = "aura_web_engines_v2"
    private let opdsSourcesKey = "aura_opds_sources_v1"

    var currentTheme: GlassAuraTheme {
        get { GlassAuraTheme(rawValue: themeRaw) ?? .cyanFrost }
        set { themeRaw = newValue.rawValue }
    }

    var enabledPinnedWebEngines: [WebSearchEngineItem] {
        webEngines.filter { $0.isEnabled && $0.isPinned }
    }

    var enabledWebEngines: [WebSearchEngineItem] {
        webEngines.filter { $0.isEnabled }
    }

    private init() {
        loadWebEngines()
        loadOPDSSources()
    }

    // MARK: - Persistence

    private func loadWebEngines() {
        if let data = UserDefaults.standard.data(forKey: webEnginesKey),
           let decoded = try? JSONDecoder().decode([WebSearchEngineItem].self, from: data),
           !decoded.isEmpty {
            self.webEngines = decoded
            return
        }

        // Migrate any user-created custom items from v1 onto Chinese-first defaults
        var merged = Self.defaultWebEngines
        if let oldData = UserDefaults.standard.data(forKey: legacyWebEnginesKey),
           let oldItems = try? JSONDecoder().decode([WebSearchEngineItem].self, from: oldData) {
            let legacyDefaultNames = Set(["Internet Archive", "Open Library", "豆瓣读书", "Google Books"])
            for item in oldItems where !legacyDefaultNames.contains(item.name) {
                if !merged.contains(where: { $0.urlTemplate == item.urlTemplate }) {
                    merged.insert(item, at: 0)
                }
            }
        }
        self.webEngines = merged
    }

    private func persistWebEngines() {
        if let data = try? JSONEncoder().encode(webEngines) {
            UserDefaults.standard.set(data, forKey: webEnginesKey)
        }
    }

    private func loadOPDSSources() {
        if let data = UserDefaults.standard.data(forKey: opdsSourcesKey),
           let decoded = try? JSONDecoder().decode([OPDSSourceItem].self, from: data) {
            self.opdsSources = decoded
            return
        }
        self.opdsSources = Self.defaultOPDSSources
    }

    private func persistOPDSSources() {
        if let data = try? JSONEncoder().encode(opdsSources) {
            UserDefaults.standard.set(data, forKey: opdsSourcesKey)
        }
    }

    // MARK: - CRUD Helpers

    func upsertWebEngine(_ item: WebSearchEngineItem) {
        if let idx = webEngines.firstIndex(where: { $0.id == item.id }) {
            webEngines[idx] = item
        } else {
            webEngines.insert(item, at: 0)
        }
    }

    func deleteWebEngine(id: UUID) {
        webEngines.removeAll { $0.id == id }
    }

    func upsertOPDSSource(_ item: OPDSSourceItem) {
        if let idx = opdsSources.firstIndex(where: { $0.id == item.id }) {
            opdsSources[idx] = item
        } else {
            opdsSources.append(item)
        }
    }

    func deleteOPDSSource(id: UUID) {
        opdsSources.removeAll { $0.id == id }
    }

    func resetDefaults() {
        webEngines = Self.defaultWebEngines
        opdsSources = Self.defaultOPDSSources
        enableIAZH = true
        enableWikisource = true
        enableGutenberg = true
        enableOpenLibrary = true
    }

    // MARK: - JSON & Remote URL Source Importer

    struct SourceBackupPayload: Codable {
        var webEngines: [WebSearchEngineItem]
        var opdsSources: [OPDSSourceItem]
    }

    func exportConfigJSON() -> String {
        let payload = SourceBackupPayload(webEngines: webEngines, opdsSources: opdsSources)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    func importConfigJSON(_ raw: String) -> Bool {
        let counts = importFromGenericJSON(raw)
        return (counts.addedWeb + counts.addedOPDS) > 0
    }

    @discardableResult
    func importFromGenericJSON(_ raw: String) -> (addedWeb: Int, addedOPDS: Int) {
        guard let data = raw.data(using: .utf8) else { return (0, 0) }

        // 1. Native AuraBooks backup JSON
        if let payload = try? JSONDecoder().decode(SourceBackupPayload.self, from: data) {
            var addedWeb = 0
            var addedOPDS = 0
            for item in payload.webEngines where !webEngines.contains(where: { $0.urlTemplate == item.urlTemplate }) {
                webEngines.append(item)
                addedWeb += 1
            }
            for item in payload.opdsSources where !opdsSources.contains(where: { $0.feedURL == item.feedURL }) {
                opdsSources.append(item)
                addedOPDS += 1
            }
            if addedWeb == 0 && addedOPDS == 0 && (!payload.webEngines.isEmpty || !payload.opdsSources.isEmpty) {
                webEngines = payload.webEngines
                opdsSources = payload.opdsSources
                return (payload.webEngines.count, payload.opdsSources.count)
            }
            return (addedWeb, addedOPDS)
        }

        // 2. Generic JSON array (e.g. third-party book source JSON with bookSourceName / searchUrl)
        guard let jsonObject = try? JSONSerialization.jsonObject(with: data),
              let array = jsonObject as? [[String: Any]] else {
            return (0, 0)
        }

        var addedWeb = 0
        for dict in array.prefix(40) {
            let name = (dict["bookSourceName"] as? String)
                ?? (dict["name"] as? String)
                ?? (dict["title"] as? String)
            let baseUrl = (dict["bookSourceUrl"] as? String)
                ?? (dict["url"] as? String)
                ?? ""
            let rawSearch = (dict["searchUrl"] as? String)
                ?? (dict["urlTemplate"] as? String)
                ?? ""

            guard let cleanName = name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !cleanName.isEmpty else { continue }

            let template = buildTemplate(baseUrl: baseUrl, searchUrl: rawSearch)
            guard !template.isEmpty,
                  let parsed = URL(string: template.replacingOccurrences(of: "{q}", with: "test")),
                  ["http", "https"].contains(parsed.scheme?.lowercased() ?? "") else {
                continue
            }

            if !webEngines.contains(where: { $0.urlTemplate == template }) {
                webEngines.append(
                    WebSearchEngineItem(
                        name: cleanName,
                        urlTemplate: template,
                        iconSystemName: "globe",
                        subtitle: "导入的外部书源",
                        isEnabled: true,
                        isPinned: true
                    )
                )
                addedWeb += 1
            }
        }
        return (addedWeb, 0)
    }

    func importFromRemoteURL(_ rawURLString: String) async -> String {
        let trimmed = rawURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return "请输入有效的 http:// 或 https:// 地址"
        }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("AuraBooks/1.2", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return "服务器返回状态码 \(http.statusCode)，无法读取该地址"
            }
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                return "无法解析远程内容编码"
            }

            let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedText.contains("<feed") && trimmedText.contains("opds") || trimmedText.contains("<entry") {
                let hostName = url.host ?? "自定义 OPDS"
                if !opdsSources.contains(where: { $0.feedURL == trimmed }) {
                    opdsSources.append(OPDSSourceItem(name: hostName, feedURL: trimmed, searchTemplate: "", isEnabled: true))
                    return "已成功订阅 OPDS 书库：\(hostName)"
                }
                return "该 OPDS 书库已在列表中"
            }

            let imported = importFromGenericJSON(trimmedText)
            if imported.addedWeb + imported.addedOPDS > 0 {
                return "导入成功：新增 \(imported.addedWeb) 个网页源、\(imported.addedOPDS) 个 OPDS"
            }
            return "未识别到可用书源格式（需为 OPDS Atom 或标准 JSON 书源）"
        } catch {
            return "网络请求失败：\(error.localizedDescription)"
        }
    }

    private func buildTemplate(baseUrl: String, searchUrl: String) -> String {
        var raw = searchUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if let commaIdx = raw.firstIndex(of: ",") {
            raw = String(raw[..<commaIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if raw.isEmpty {
            return baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        raw = raw.replacingOccurrences(of: "{{key}}", with: "{q}")
            .replacingOccurrences(of: "{{searchKey}}", with: "{q}")
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return raw
        }
        let cleanBase = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanPath = raw.hasPrefix("/") ? raw : "/\(raw)"
        return cleanBase + cleanPath
    }

    // MARK: - Chinese-First Legitimate Defaults

    static let defaultWebEngines: [WebSearchEngineItem] = [
        WebSearchEngineItem(
            name: "中文维基文库",
            urlTemplate: "https://zh.wikisource.org/w/index.php?search={q}",
            iconSystemName: "text.book.closed",
            subtitle: "中文古典文学与公版全集",
            isEnabled: true,
            isPinned: true
        ),
        WebSearchEngineItem(
            name: "Internet Archive 中文",
            urlTemplate: "https://archive.org/search?query={q}+AND+mediatype%3Atexts",
            iconSystemName: "building.columns",
            subtitle: "全球公益图书馆中文馆藏",
            isEnabled: true,
            isPinned: true
        ),
        WebSearchEngineItem(
            name: "微信读书",
            urlTemplate: "https://weread.qq.com/web/search/books?keyword={q}",
            iconSystemName: "book.pages",
            subtitle: "正版中文出版与网文检索",
            isEnabled: true,
            isPinned: true
        ),
        WebSearchEngineItem(
            name: "起点中文网",
            urlTemplate: "https://www.qidian.com/so/{q}.html",
            iconSystemName: "sparkles",
            subtitle: "中文原创小说官方站",
            isEnabled: true,
            isPinned: true
        ),
        WebSearchEngineItem(
            name: "番茄小说",
            urlTemplate: "https://fanqienovel.com/search/{q}",
            iconSystemName: "flame",
            subtitle: "免费正版中文网络小说",
            isEnabled: true,
            isPinned: true
        ),
        WebSearchEngineItem(
            name: "晋江文学城",
            urlTemplate: "https://www.jjwxc.net/search.php?kw={q}&t=1",
            iconSystemName: "heart.text.square",
            subtitle: "女性向原创言情文学站",
            isEnabled: true,
            isPinned: true
        ),
        WebSearchEngineItem(
            name: "CText 古籍",
            urlTemplate: "https://ctext.org/searchbooks.pl?if=gb&searchu={q}",
            iconSystemName: "scroll",
            subtitle: "中国哲学书电子化计划",
            isEnabled: true,
            isPinned: true
        ),
        WebSearchEngineItem(
            name: "豆瓣读书",
            urlTemplate: "https://m.douban.com/search/?query={q}&type=1001",
            iconSystemName: "magnifyingglass.circle",
            subtitle: "中文书目与评分简介",
            isEnabled: true,
            isPinned: true
        )
    ]

    static let defaultOPDSSources: [OPDSSourceItem] = [
        OPDSSourceItem(
            name: "Standard Ebooks",
            feedURL: "https://standardebooks.org/feeds/opds/all",
            searchTemplate: "https://standardebooks.org/feeds/opds/all?query={q}",
            isEnabled: false
        )
    ]
}
