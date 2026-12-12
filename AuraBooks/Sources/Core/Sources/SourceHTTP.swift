import Foundation

// MARK: - 极简 HTML 抽取（无第三方依赖）

enum HTMLX {
    struct Match {
        let full: String
        let groups: [String]
    }

    static func matches(_ pattern: String, in text: String, options: NSRegularExpression.Options = [.dotMatchesLineSeparators, .caseInsensitive]) -> [Match] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        return re.matches(in: text, options: [], range: range).map { m in
            var groups: [String] = []
            for i in 0..<m.numberOfRanges {
                let r = m.range(at: i)
                groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
            }
            return Match(full: groups.first ?? "", groups: groups)
        }
    }

    static func first(_ pattern: String, in text: String) -> [String]? {
        matches(pattern, in: text).first?.groups
    }

    static func stripTags(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "(?is)<script.*?</script>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?is)<style.*?</style>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?is)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?is)</(p|div|h[1-6]|li|tr)>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?is)<[^>]+>", with: "", options: .regularExpression)
        return decodeEntities(s)
    }

    static func decodeEntities(_ s: String) -> String {
        var out = s
        let named: [String: String] = [
            "&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
            "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&mdash;": "—",
            "&ndash;": "–", "&hellip;": "…", "&middot;": "·", "&ldquo;": "“",
            "&rdquo;": "”", "&lsquo;": "‘", "&rsquo;": "’"
        ]
        for (k, v) in named { out = out.replacingOccurrences(of: k, with: v) }
        // 数字实体 &#123; / &#x1F600;
        if let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            let ns = out as NSString
            let ms = re.matches(in: out, options: [], range: NSRange(location: 0, length: ns.length))
            for m in ms.reversed() {
                let hex = ns.substring(with: m.range(at: 1)) == "x"
                let digits = ns.substring(with: m.range(at: 2))
                let code = UInt32(digits, radix: hex ? 16 : 10) ?? 32
                let scalar = Unicode.Scalar(code) ?? " "
                out = (out as NSString).replacingCharacters(in: m.range, with: String(Character(scalar)))
            }
        }
        return out
    }

    /// 去掉多余空行，保留段落
    static func tidy(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        var out: [String] = []
        var blank = 0
        for raw in lines {
            let line = raw.replacingOccurrences(of: "\u{00a0}", with: " ")
                .trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                blank += 1
                if blank <= 1 { out.append("") }
            } else {
                blank = 0
                out.append(line)
            }
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 带 cookie 的 HTTP

@MainActor
final class SourceHTTP {
    static let shared = SourceHTTP()

    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 22
        cfg.timeoutIntervalForResource = 45
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        session = URLSession(configuration: cfg)
    }

    func data(url: URL, cookie: String? = nil, referer: String? = nil, accept: String? = nil) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        req.setValue(accept ?? "text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        if let referer { req.setValue(referer, forHTTPHeaderField: "Referer") }
        if let cookie, !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { return data }
        guard (200...299).contains(http.statusCode) else {
            throw SourceError.http(http.statusCode)
        }
        return data
    }

    func text(url: URL, cookie: String? = nil, referer: String? = nil) async throws -> String {
        let data = try await data(url: url, cookie: cookie, referer: referer)
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: String.Encoding(rawValue: 0x80000632))
            ?? ""
    }

    func json(url: URL, cookie: String? = nil) async throws -> Any {
        let data = try await data(url: url, cookie: cookie, accept: "application/json")
        return (try? JSONSerialization.jsonObject(with: data)) ?? [:]
    }

    /// 跟随重定向拿到最终文件地址（不下载正文）
    func resolveFinalURL(url: URL, cookie: String? = nil) async throws -> URL {
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        if let cookie, !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        req.httpMethod = "HEAD"
        let (_, resp) = try await session.data(for: req)
        return resp.url ?? url
    }

    /// 表单 POST，返回响应体与响应头（用于取 Set-Cookie 与状态码）
    func postForm(url: URL, fields: [String: String], extraHeaders: [String: String] = [:]) async throws -> (Data, HTTPURLResponse?) {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        let body = fields
            .map { k, v in "\(k)=\(v.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? v)" }
            .joined(separator: "&")
        req.httpBody = body.data(using: .utf8)
        let (data, resp) = try await session.data(for: req)
        return (data, resp as? HTTPURLResponse)
    }

    /// 下载到临时文件
    func download(request: URLRequest) async throws -> (URL, String) {
        let (temp, resp) = try await session.download(for: request)
        let name = resp.suggestedFilename ?? "download"
        return (temp, name)
    }

    static func isChallenge(body: String, status: Int) -> Bool {
        if status == 403 || status == 429 || status == 503 { return true }
        let markers = ["DDoS-Guard", "ddos-guard", "Just a moment", "challenge-platform",
                       "cf-browser-verification", "Checking your browser", "请稍候"]
        return markers.contains { body.localizedCaseInsensitiveContains($0) }
    }
}

enum SourceError: LocalizedError {
    case http(Int)
    case challenge
    case needCredential(String)
    case parse(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .http(let code): return "站点返回 HTTP \(code)"
        case .challenge: return "站点要求人机校验，请在设置里打开内置浏览器过一次"
        case .needCredential(let s): return s
        case .parse(let s): return "解析失败：\(s)"
        case .network(let s): return "网络错误：\(s)"
        }
    }
}
