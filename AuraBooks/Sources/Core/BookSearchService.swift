import Foundation

@MainActor
final class BookSearchService: ObservableObject {
    @Published var results: [BookItem] = []
    @Published var isSearching: Bool = false
    @Published var lastError: String?
    @Published var activeQuery: String = ""
    @Published var sourceErrors: [String] = []

    private var hasLoadedFeatured = false

    func loadFeaturedIfNeeded(store: SourceStore) async {
        guard !hasLoadedFeatured, results.isEmpty else { return }
        hasLoadedFeatured = true

        // 首页给一组经典：维基文库与 ctext 都能直接出结果
        guard SourceRegistry.shared.activeKinds.contains(where: { $0 == .wikisource || $0 == .ctext }) else { return }
        isSearching = true
        defer { isSearching = false }

        let seed = "紅樓夢"
        let payload = await SourceRegistry.shared.search(seed)
        if activeQuery.isEmpty, !payload.items.isEmpty {
            self.results = Array(payload.items.prefix(24))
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
        sourceErrors = []
        defer { isSearching = false }

        let payload = await SourceRegistry.shared.search(trimmed)

        // Preserve responsive UI if a newer query superseded this one
        guard activeQuery == trimmed else { return }

        results = payload.items
        sourceErrors = payload.errors

        if payload.items.isEmpty {
            lastError = payload.errors.first
                ?? "没有找到结果。安娜与 Z-Library 需要先过校验；中文小说可试「维基文库」或换关键词。"
        }
    }
}
