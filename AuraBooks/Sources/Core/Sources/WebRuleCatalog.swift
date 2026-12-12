import Foundation

// MARK: - 通用网页书源规则

/// 一条「正则驱动」的网页书源规则。加一个源 = 往 `WebRuleCatalog.all` 里加一条，不用改代码。
struct WebRule: Identifiable, Hashable {
    let id: String
    let name: String
    let group: String
    /// 站点根，末尾不带斜杠
    let base: String
    /// 搜索地址，{q} 会被 URL 编码替换，{page} 是页码
    let searchURL: String
    /// "utf8" 或 "gbk"
    let charset: String
    /// 搜索结果条目：第 1 组 = 书籍相对/绝对地址，第 2 组 = 书名
    let itemPattern: String
    /// 可选：在第 1 个分组内再取作者
    let authorPattern: String?
    /// 目录页：第 1 组 = 章节相对/绝对地址
    let tocPattern: String
    /// 正文页：第 1 组 = 正文 HTML 片段
    let contentPattern: String
    /// 需要用户自备 cookie 的键（空 = 不需要）
    let cookieKey: String
    /// 默认是否开启
    let defaultOn: Bool
    /// 备注（显示在设置页）
    let note: String
    /// 需要大陆网络才连得上（只影响展示标签）
    let needsChinaNetwork: Bool

    var isBuiltIn: Bool { true }
}

enum WebRuleCatalog {
    /// 已用 curl 实测过的：Standard Ebooks 搜索页返回 /ebooks/<作者>/<书> 链接
    /// 未验证的（中文站）默认关闭，开启后若被墙会提示「被拦，需要过盾」
    static let all: [WebRule] = [
        WebRule(
            id: "standardebooks",
            name: "Standard Ebooks",
            group: "公版精品",
            base: "https://standardebooks.org",
            searchURL: "https://standardebooks.org/ebooks?query={q}",
            charset: "utf8",
            itemPattern: "<a href=\"(/ebooks/[a-z0-9\\-]+/[a-z0-9\\-]+)\"[^>]*>([^<]{2,120})</a>",
            authorPattern: nil,
            tocPattern: "<a href=\"(#[^\"]*|/ebooks/[a-z0-9\\-]+/[a-z0-9\\-]+/text/[^\"]+)\"",
            contentPattern: "(?is)<section[^>]*id=\"chapter-[^\"]*\"[^>]*>(.*?)</section>",
            cookieKey: "",
            defaultOn: true,
            note: "手工排版的高质量公版 EPUB，英文为主，下载即读",
            needsChinaNetwork: false
        ),
        WebRule(
            id: "shuge",
            name: "书格",
            group: "中文古籍",
            base: "https://www.shuge.org",
            searchURL: "https://www.shuge.org/?s={q}",
            charset: "utf8",
            itemPattern: "<h2[^>]*>\\s*<a[^>]+href=\"(https://www\\.shuge\\.org/[a-z0-9\\-]{4,80}/)\"[^>]*>([^<]{2,80})</a>",
            authorPattern: nil,
            tocPattern: "<a[^>]+href=\"(https://www\\.shuge\\.org/[a-z0-9\\-]{4,80}/)\"",
            contentPattern: "(?is)<div class=\"entry-content\">(.*?)</div>",
            cookieKey: "",
            defaultOn: true,
            note: "影印古籍 PDF，多为扫描件，体积较大",
            needsChinaNetwork: false
        ),
        WebRule(
            id: "bqg128",
            name: "笔趣阁（bqg128）",
            group: "中文小说",
            base: "https://www.bqg128.com",
            searchURL: "https://www.bqg128.com/search.php?q={q}",
            charset: "gbk",
            itemPattern: "<a href=\"(/book/\\d+/)\"[^>]*>([^<]{2,40})</a>",
            authorPattern: nil,
            tocPattern: "<a href=\"(/book/\\d+/\\d+\\.html)\"[^>]*>",
            contentPattern: "(?is)<div id=\"content\"[^>]*>(.*?)</div>",
            cookieKey: "aura_cookie_bqg128",
            defaultOn: false,
            note: "国内网络可用；被 Cloudflare 拦时用「网页源」过一次校验",
            needsChinaNetwork: true
        ),
        WebRule(
            id: "zwdu",
            name: "顶点小说（zwdu）",
            group: "中文小说",
            base: "https://www.zwdu.com",
            searchURL: "https://www.zwdu.com/search.php?q={q}",
            charset: "gbk",
            itemPattern: "<a href=\"(/book/\\d+/)\"[^>]*>([^<]{2,40})</a>",
            authorPattern: nil,
            tocPattern: "<a href=\"(/book/\\d+/\\d+\\.html)\"[^>]*>",
            contentPattern: "(?is)<div id=\"content\"[^>]*>(.*?)</div>",
            cookieKey: "aura_cookie_zwdu",
            defaultOn: false,
            note: "国内网络可用；章节多，抓取整本需要一点时间",
            needsChinaNetwork: true
        ),
        WebRule(
            id: "xbiquge",
            name: "新笔趣阁（xbiquge）",
            group: "中文小说",
            base: "https://www.xbiquge.bz",
            searchURL: "https://www.xbiquge.bz/search.php?keyword={q}",
            charset: "gbk",
            itemPattern: "<a href=\"(/book/\\d+/)\"[^>]*>([^<]{2,40})</a>",
            authorPattern: nil,
            tocPattern: "<a href=\"(/book/\\d+/\\d+\\.html)\"[^>]*>",
            contentPattern: "(?is)<div id=\"content\"[^>]*>(.*?)</div>",
            cookieKey: "aura_cookie_xbiquge",
            defaultOn: false,
            note: "国内网络可用；站点常换域名，失效时在设置里改域名",
            needsChinaNetwork: true
        ),
        WebRule(
            id: "23qb",
            name: "铅笔小说（23qb）",
            group: "中文小说",
            base: "https://www.23qb.com",
            searchURL: "https://www.23qb.com/search.php?keyword={q}",
            charset: "gbk",
            itemPattern: "<a href=\"(/book/\\d+/)\"[^>]*>([^<]{2,40})</a>",
            authorPattern: nil,
            tocPattern: "<a href=\"(/book/\\d+/\\d+\\.html)\"[^>]*>",
            contentPattern: "(?is)<div id=\"chaptercontent\"[^>]*>(.*?)</div>",
            cookieKey: "aura_cookie_23qb",
            defaultOn: false,
            note: "国内网络可用；有 Cloudflare，建议先过盾",
            needsChinaNetwork: true
        ),
        WebRule(
            id: "69shuba",
            name: "69书吧",
            group: "中文小说",
            base: "https://www.69shuba.com",
            searchURL: "https://www.69shuba.com/modules/article/search.php?searchkey={q}",
            charset: "gbk",
            itemPattern: "<a href=\"(https://www\\.69shuba\\.com/book/\\d+\\.htm)\"[^>]*>([^<]{2,40})</a>",
            authorPattern: nil,
            tocPattern: "<a href=\"(https://www\\.69shuba\\.com/txt/\\d+/\\d+)\"[^>]*>",
            contentPattern: "(?is)<div class=\"txtnav\"[^>]*>(.*?)</div>",
            cookieKey: "aura_cookie_69shuba",
            defaultOn: false,
            note: "国内网络可用；缺字/防盗版段落比较常见",
            needsChinaNetwork: true
        ),
    ]

    static func rule(id: String) -> WebRule? { all.first { $0.id == id } }
}
