import Foundation
import SwiftUI

@MainActor
final class SourceStore: ObservableObject {
    static let shared = SourceStore()

    @AppStorage("aura_glass_theme") var themeRaw: String = GlassAuraTheme.cyanFrost.rawValue

    @Published var webEngines: [WebSearchEngineItem] = [] {
        didSet { persistWebEngines() }
    }

    @Published var opdsSources: [OPDSSourceItem] = [] {
        didSet { persistOPDSSources() }
    }

    private let webEnginesKey = "aura_web_engines_v1"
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
        // 内置网页检索项已删除：清掉旧版本留下的内置条目，只保留用户自己加的
        let migrated = "aura_web_engines_purged_v2"
        let legacyNames = Set(Self.legacyWebEngines.map(\.name))
        if !UserDefaults.standard.bool(forKey: migrated) {
            if let data = UserDefaults.standard.data(forKey: webEnginesKey),
               let decoded = try? JSONDecoder().decode([WebSearchEngineItem].self, from: data) {
                let kept = decoded.filter { !legacyNames.contains($0.name) }
                if let out = try? JSONEncoder().encode(kept) {
                    UserDefaults.standard.set(out, forKey: webEnginesKey)
                }
            }
            UserDefaults.standard.set(true, forKey: migrated)
        }

        if let data = UserDefaults.standard.data(forKey: webEnginesKey),
           let decoded = try? JSONDecoder().decode([WebSearchEngineItem].self, from: data) {
            self.webEngines = decoded
            return
        }
        self.webEngines = []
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
        webEngines = []
        opdsSources = Self.defaultOPDSSources
    }

    // MARK: - JSON Backup Export / Import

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
        guard let data = raw.data(using: .utf8),
              let payload = try? JSONDecoder().decode(SourceBackupPayload.self, from: data) else {
            return false
        }
        if !payload.webEngines.isEmpty {
            webEngines = payload.webEngines
        }
        if !payload.opdsSources.isEmpty {
            opdsSources = payload.opdsSources
        }
        return true
    }

    // MARK: - Built-in Legitimate Defaults

    static let defaultWebEngines: [WebSearchEngineItem] = []

    static let legacyWebEngines: [WebSearchEngineItem] = [
        WebSearchEngineItem(
            name: "Internet Archive",
            urlTemplate: "https://archive.org/search?query={q}&and[]=mediatype%3A%22texts%22",
            iconSystemName: "building.columns",
            subtitle: "全球数字档案馆文本检索",
            isEnabled: true,
            isPinned: true
        ),
        WebSearchEngineItem(
            name: "豆瓣读书",
            urlTemplate: "https://m.douban.com/search/?query={q}&type=1001",
            iconSystemName: "text.book.closed",
            subtitle: "中文书籍评分与书目信息",
            isEnabled: true,
            isPinned: true
        ),
        WebSearchEngineItem(
            name: "Google Books",
            urlTemplate: "https://www.google.com/search?tbm=bks&q={q}",
            iconSystemName: "magnifyingglass.circle",
            subtitle: "图书全文与出版索引",
            isEnabled: true,
            isPinned: true
        )
    ]

    static let defaultOPDSSources: [OPDSSourceItem] = []
}
