import Foundation

/// 聚合搜索：一次请求同时问所有已启用的书源，并把每个源的命中数与失败原因摊开给界面看。
@MainActor
final class BookSearchService: ObservableObject {
    @Published var results: [BookItem] = []
    @Published var isSearching: Bool = false
    @Published var lastError: String?
    @Published var activeQuery: String = ""
    @Published var sourceErrors: [String] = []
    @Published var report: [SourceReport] = []

    /// 用于丢掉过期请求的结果
    private var searchToken = UUID()
    private var hasLoadedFeatured = false

    /// 按 sourceName 汇总的命中数，供筛选胶囊使用
    var countsBySource: [(name: String, count: Int)] {
        var map: [String: Int] = [:]
        for item in results {
            map[item.sourceName, default: 0] += 1
        }
        return map
            .map { (name: $0.key, count: $0.value) }
            .sorted { lhs, rhs in lhs.count == rhs.count ? lhs.name < rhs.name : lhs.count > rhs.count }
    }

    func sourceNames() -> [String] {
        countsBySource.map(\.name)
    }

    // MARK: 首屏

    func loadFeaturedIfNeeded(store: SourceStore) async {
        guard !hasLoadedFeatured, results.isEmpty else { return }
        hasLoadedFeatured = true

        guard !SourceRegistry.shared.activeKinds.isEmpty else { return }
        isSearching = true
        defer { isSearching = false }

        let payload = await SourceRegistry.shared.search("紅樓夢")
        if activeQuery.isEmpty, !payload.items.isEmpty {
            self.results = Array(payload.items.prefix(24))
            self.report = payload.report
            self.lastError = nil
        }
    }

    // MARK: 搜索

    func search(query: String, store: SourceStore) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        activeQuery = trimmed

        if trimmed.isEmpty {
            hasLoadedFeatured = false
            results = []
            report = []
            sourceErrors = []
            lastError = nil
            await loadFeaturedIfNeeded(store: store)
            return
        }

        let token = UUID()
        searchToken = token

        isSearching = true
        lastError = nil
        sourceErrors = []
        report = []

        let payload = await SourceRegistry.shared.search(trimmed)

        // 已经有更新的搜索了，这次结果直接丢弃
        guard searchToken == token else { return }

        isSearching = false
        results = payload.items
        sourceErrors = payload.errors
        report = payload.report

        if payload.items.isEmpty {
            lastError = payload.errors.first
                ?? "所有书源都没有命中。换个关键词，或去「书源」页确认安娜 / Z-Library 是否已登录。"
        }
    }

    /// 切换「只看某个源」时不需要重新联网
    func items(from sourceName: String?) -> [BookItem] {
        guard let sourceName else { return results }
        return results.filter { $0.sourceName == sourceName }
    }
}
