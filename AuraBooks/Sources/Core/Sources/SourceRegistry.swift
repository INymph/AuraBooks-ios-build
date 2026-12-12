import Foundation

// MARK: - 书源注册表：统一搜索与「App 内直接下载」

struct SourceReport: Identifiable, Hashable {
    let id: String
    let name: String
    let count: Int
    let error: String?
    let needsCredential: Bool

    var isReady: Bool { error == nil }
}

@MainActor
final class SourceRegistry {
    static let shared = SourceRegistry()

    var enableAnnas: Bool {
        get { UserDefaults.standard.object(forKey: "aura_on_annas") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "aura_on_annas") }
    }
    var enableZLibrary: Bool {
        get { UserDefaults.standard.object(forKey: "aura_on_zlibrary") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "aura_on_zlibrary") }
    }
    var enableWikisource: Bool {
        get { UserDefaults.standard.object(forKey: "aura_on_wikisource") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "aura_on_wikisource") }
    }
    var enableCtext: Bool {
        get { UserDefaults.standard.object(forKey: "aura_on_ctext") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "aura_on_ctext") }
    }
    var enableNovel: Bool {
        get { UserDefaults.standard.object(forKey: "aura_on_novel") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "aura_on_novel") }
    }

    var activeKinds: [SourceKind] {
        var out: [SourceKind] = []
        if enableAnnas { out.append(.annas) }
        if enableZLibrary { out.append(.zlibrary) }
        if enableWikisource { out.append(.wikisource) }
        if enableCtext { out.append(.ctext) }
        if enableNovel && !NovelSiteSource.shared.enabledSites.isEmpty { out.append(.novel) }
        return out
    }

    // MARK: 搜索

    func search(_ rawQuery: String, page: Int = 1) async -> (items: [BookItem], errors: [String], report: [SourceReport]) {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return ([], [], []) }
        let kinds = activeKinds
        guard !kinds.isEmpty else { return ([], ["没有启用任何书源，去「设置 → 书源」打开一个"], []) }
        var report: [SourceReport] = []

        var collected: [BookItem] = []
        var errors: [String] = []

        await withTaskGroup(of: (SourceKind, Result<[BookItem], Error>).self) { group in
            for kind in kinds {
                group.addTask { [weak self] in
                    guard let self else { return (kind, .success([])) }
                    do {
                        let items = try await self.searchOne(kind: kind, query: query, page: page)
                        return (kind, .success(items))
                    } catch {
                        return (kind, .failure(error))
                    }
                }
            }
            for await (kind, result) in group {
                switch result {
                case .success(let items):
                    collected.append(contentsOf: items)
                    report.append(SourceReport(id: kind.rawValue, name: kind.shortName, count: items.count,
                                               error: nil, needsCredential: kind.needsCredential))
                case .failure(let error):
                    errors.append("\(kind.shortName)：\(error.localizedDescription)")
                    report.append(SourceReport(id: kind.rawValue, name: kind.shortName, count: 0,
                                               error: error.localizedDescription,
                                               needsCredential: kind.needsCredential))
                }
            }
        }

        // 规则驱动的网页书源（数据驱动，加源只改 WebRuleCatalog）
        let rules = WebRuleSource.shared.activeRules
        if !rules.isEmpty {
            await withTaskGroup(of: (String, Result<[BookItem], Error>).self) { group in
                for rule in rules {
                    group.addTask { [weak self] in
                        guard let self else { return (rule.name, .success([])) }
                        do {
                            return (rule.name, .success(try await WebRuleSource.shared.search(query, rule: rule, page: page)))
                        } catch {
                            return (rule.name, .failure(error))
                        }
                    }
                }
                for await (name, result) in group {
                    switch result {
                    case .success(let items):
                        collected.append(contentsOf: items)
                        report.append(SourceReport(id: "rule:\(name)", name: name, count: items.count,
                                                   error: nil, needsCredential: false))
                    case .failure(let error):
                        errors.append("\(name)：\(error.localizedDescription)")
                        report.append(SourceReport(id: "rule:\(name)", name: name, count: 0,
                                                   error: error.localizedDescription,
                                                   needsCredential: false))
                    }
                }
            }
        }

        // 直链优先，其次按来源
        let sorted = collected.sorted { lhs, rhs in
            if lhs.primaryDownloadLink != nil && rhs.primaryDownloadLink == nil { return true }
            if lhs.primaryDownloadLink == nil && rhs.primaryDownloadLink != nil { return false }
            return lhs.sourceName < rhs.sourceName
        }
        return (sorted, errors, report)
    }

    private func searchOne(kind: SourceKind, query: String, page: Int) async throws -> [BookItem] {
        switch kind {
        case .annas:
            return try await AnnasSource.shared.search(query, page: page)
        case .zlibrary:
            return try await ZLibrarySource.shared.search(query, page: page)
        case .wikisource:
            return try await WikisourceSource.shared.search(query, page: page)
        case .ctext:
            return try await CtextSource.shared.search(query, page: page)
        case .novel:
            var all: [BookItem] = []
            var lastError: Error?
            for site in NovelSiteSource.shared.enabledSites {
                do {
                    all.append(contentsOf: try await NovelSiteSource.shared.search(query, site: site, page: page))
                } catch {
                    lastError = error
                }
            }
            if all.isEmpty, let lastError { throw lastError }
            return all
        }
    }

    // MARK: 下载（不跳转，全部在 App 内完成）

    enum DownloadOutcome {
        case started(String)          // 已开始远程下载
        case imported(String)         // 已合成并入库
    }

    func beginDownload(_ book: BookItem, manager: DownloadManager) async throws -> DownloadOutcome {
        let plan = try await resolve(book)

        switch plan.action {
        case .remote(let url, let headers):
            var format = book.links.first?.format ?? .epub
            if let guess = BookFormatKind.isEbookExtension(url.pathExtension) ? BookFormatKind(rawValue: url.pathExtension.lowercased()) : nil {
                format = guess
            }
            if format == .web { format = .epub }
            let link = BookDownloadLink(format: format, url: url, label: plan.note ?? "下载")
            manager.startDownload(book: book, link: link, httpHeaders: headers)
            return .started(plan.note ?? "已开始下载")

        case .synthText(let text, let suggestedName):
            let url = try Self.writeTemp(text: text, name: suggestedName)
            let saved = manager.importExternalFile(from: url,
                                                   suggestedFilename: suggestedName,
                                                   title: book.title,
                                                   author: book.author,
                                                   sourceName: book.sourceName,
                                                   coverURLString: book.coverURL?.absoluteString,
                                                   moveInsteadOfCopy: true)
            guard saved != nil else { throw SourceError.parse("合成文本保存失败") }
            return .imported(plan.note ?? "已合成并加入书架")
        }
    }

    func resolve(_ book: BookItem) async throws -> DownloadPlan {
        switch book.origin {
        case .direct:
            guard let link = book.primaryDownloadLink else {
                throw SourceError.parse("这本书没有可下载的链接")
            }
            return DownloadPlan(action: .remote(link.url, [:]), note: link.label)

        case .annas(let md5):
            return try await AnnasSource.shared.resolveDownload(md5: md5)

        case .zlibrary(let path):
            return try await ZLibrarySource.shared.resolveDownload(bookPath: path)

        case .wikisource(let page):
            return try await WikisourceSource.shared.buildText(page: page)

        case .ctext(let urn):
            return try await CtextSource.shared.buildText(urn: urn)

        case .novelSite(let host, let path):
            return try await NovelSiteSource.shared.buildText(host: host, bookPath: path)

        case .webRule(let ruleID, let bookURL):
            guard let rule = WebRuleCatalog.rule(id: ruleID) else {
                throw SourceError.parse("这条规则已经不存在了")
            }
            return try await WebRuleSource.shared.buildText(rule: rule, bookURL: bookURL)
        }
    }

    private static func writeTemp(text: String, name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = dir.appendingPathComponent(safe.isEmpty ? "book.txt" : safe)
        try text.data(using: .utf8)?.write(to: url, options: .atomic)
        return url
    }
}
