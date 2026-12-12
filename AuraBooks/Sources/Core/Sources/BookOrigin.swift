import Foundation

// MARK: - 书源种类

enum SourceKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case annas
    case zlibrary
    case wikisource
    case ctext
    case novel

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .annas: return "安娜的档案"
        case .zlibrary: return "Z-Library"
        case .wikisource: return "维基文库"
        case .ctext: return "中国哲学书电子化"
        case .novel: return "中文小说"
        }
    }

    var shortName: String {
        switch self {
        case .annas: return "安娜"
        case .zlibrary: return "Z-Lib"
        case .wikisource: return "文库"
        case .ctext: return "ctext"
        case .novel: return "小说"
        }
    }

    var iconSystemName: String {
        switch self {
        case .annas: return "archivebox"
        case .zlibrary: return "books.vertical"
        case .wikisource: return "book.closed"
        case .ctext: return "character.book.closed"
        case .novel: return "text.book.closed"
        }
    }

    var subtitle: String {
        switch self {
        case .annas: return "全球最大的开放影子图书馆，需会员密钥"
        case .zlibrary: return "自备域名与登录 cookie，App 内直接下载"
        case .wikisource: return "维基文库，公共领域中文古籍与小说全文"
        case .ctext: return "中国哲学书电子化计划，先秦至清典籍"
        case .novel: return "笔趣阁类站点，整本章节合并为 TXT"
        }
    }

    /// 需要用户在设置里配置凭据
    var needsCredential: Bool {
        switch self {
        case .annas, .zlibrary: return true
        default: return false
        }
    }
}

// MARK: - 下载来源（决定 App 内如何拿到文件）

enum BookOrigin: Hashable, Codable {
    /// 链接本身就是可下载文件
    case direct
    /// 安娜的档案：凭 md5 走 fast_download 或慢速页解析
    case annas(md5: String)
    /// Z-Library：书页地址，下载链接需要二次解析
    case zlibrary(bookPath: String)
    /// 维基文库：页面标题，抓正文合成 TXT
    case wikisource(page: String)
    /// ctext：urn，抓正文合成 TXT
    case ctext(urn: String)
    /// 笔趣阁类：站点主机 + 书页地址，抓章节合成 TXT
    case novelSite(host: String, bookPath: String)
    /// 规则驱动的网页书源：规则 id + 书页地址，抓章节合成 TXT
    case webRule(ruleID: String, bookURL: String)

    var isDirect: Bool {
        if case .direct = self { return true }
        return false
    }

    /// 需要抓正文合成 TXT 的来源
    var isTextSource: Bool {
        switch self {
        case .wikisource, .ctext, .novelSite, .webRule: return true
        case .direct, .annas, .zlibrary: return false
        }
    }

    var sourceKind: SourceKind? {
        switch self {
        case .direct: return nil
        case .annas: return .annas
        case .zlibrary: return .zlibrary
        case .wikisource: return .wikisource
        case .ctext: return .ctext
        case .novelSite, .webRule: return .novel
        }
    }
}

// MARK: - 下载计划

struct DownloadPlan {
    enum Action {
        /// 直接给 URLSession 下载
        case remote(URL, [String: String])
        /// 本地合成文本文件后入库
        case synthText(String, suggestedName: String)
    }

    let action: Action
    let note: String?
}
