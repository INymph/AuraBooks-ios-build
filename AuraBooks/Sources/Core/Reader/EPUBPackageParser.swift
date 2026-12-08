import Foundation

struct EPUBChapter: Identifiable, Equatable {
    let id: String
    let index: Int
    var title: String
    let fileURL: URL
}

struct EPUBTOCEntry: Identifiable, Equatable {
    let id: String
    let title: String
    let chapterIndex: Int
    let fragment: String?
}

struct EPUBBookPackage {
    let title: String
    let chapters: [EPUBChapter]
    let toc: [EPUBTOCEntry]
    let rootDirectory: URL
}

enum EPUBParseError: LocalizedError {
    case noReadableChapters

    var errorDescription: String? {
        switch self {
        case .noReadableChapters:
            return "未在 EPUB 中找到可阅读的章节文件。"
        }
    }
}

struct EPUBPackageParser {
    static func parse(rootDirectory: URL, fallbackTitle: String) throws -> EPUBBookPackage {
        let opfURL = findOPFURL(in: rootDirectory)

        var manifest: [String: (href: String, mediaType: String, properties: String)] = [:]
        var spineIds: [String] = []
        var tocIdFromSpine: String?
        var packageTitle: String = fallbackTitle

        if let opfURL, let opfData = try? Data(contentsOf: opfURL) {
            let opfDelegate = OPFDelegate()
            let parser = XMLParser(data: opfData)
            parser.delegate = opfDelegate
            parser.shouldProcessNamespaces = false
            parser.parse()

            manifest = opfDelegate.manifest
            spineIds = opfDelegate.spineIds
            tocIdFromSpine = opfDelegate.spineTocId
            if let parsedTitle = opfDelegate.bookTitle, !parsedTitle.isEmpty {
                packageTitle = parsedTitle
            }
        }

        let opfDir = opfURL?.deletingLastPathComponent() ?? rootDirectory
        var chapters: [EPUBChapter] = []

        for idref in spineIds {
            guard let item = manifest[idref],
                  let resolved = resolveRelativeURL(href: item.href, baseDir: opfDir),
                  FileManager.default.fileExists(atPath: resolved.path) else {
                continue
            }
            let idx = chapters.count
            chapters.append(
                EPUBChapter(
                    id: "\(idx)::\(resolved.lastPathComponent)",
                    index: idx,
                    title: "",
                    fileURL: resolved
                )
            )
        }

        // Ultimate fallback for malformed OPF or empty spine: scan HTML/XHTML files
        if chapters.isEmpty {
            let fallbackFiles = discoverFallbackHTMLFiles(in: rootDirectory)
            for (idx, url) in fallbackFiles.enumerated() {
                chapters.append(
                    EPUBChapter(
                        id: "\(idx)::\(url.lastPathComponent)",
                        index: idx,
                        title: "",
                        fileURL: url
                    )
                )
            }
        }

        guard !chapters.isEmpty else {
            throw EPUBParseError.noReadableChapters
        }

        // Parse TOC (NCX or EPUB 3 Nav)
        var tocEntries: [EPUBTOCEntry] = []

        let ncxItem = tocIdFromSpine.flatMap { manifest[$0] }
            ?? manifest.values.first(where: { $0.mediaType.lowercased().contains("dtbncx") || $0.href.lowercased().hasSuffix(".ncx") })

        if let ncxItem,
           let ncxURL = resolveRelativeURL(href: ncxItem.href, baseDir: opfDir),
           let ncxData = try? Data(contentsOf: ncxURL) {
            let ncxDelegate = NCXDelegate()
            let parser = XMLParser(data: ncxData)
            parser.delegate = ncxDelegate
            parser.shouldProcessNamespaces = false
            parser.parse()

            let ncxBase = ncxURL.deletingLastPathComponent()
            for (idx, raw) in ncxDelegate.items.enumerated() {
                if let match = matchChapter(src: raw.src, baseDir: ncxBase, chapters: chapters) {
                    tocEntries.append(
                        EPUBTOCEntry(
                            id: "ncx::\(idx)",
                            title: raw.title,
                            chapterIndex: match.chapterIndex,
                            fragment: match.fragment
                        )
                    )
                }
            }
        }

        if tocEntries.isEmpty,
           let navItem = manifest.values.first(where: { $0.properties.lowercased().contains("nav") }),
           let navURL = resolveRelativeURL(href: navItem.href, baseDir: opfDir),
           let navHTML = try? String(contentsOf: navURL, encoding: .utf8) {
            let navBase = navURL.deletingLastPathComponent()
            let rawLinks = extractNavLinks(from: navHTML)
            for (idx, raw) in rawLinks.enumerated() {
                if let match = matchChapter(src: raw.href, baseDir: navBase, chapters: chapters) {
                    tocEntries.append(
                        EPUBTOCEntry(
                            id: "nav::\(idx)",
                            title: raw.title,
                            chapterIndex: match.chapterIndex,
                            fragment: match.fragment
                        )
                    )
                }
            }
        }

        // Apply TOC titles onto chapters
        for entry in tocEntries {
            if chapters[entry.chapterIndex].title.isEmpty {
                chapters[entry.chapterIndex].title = entry.title
            }
        }

        // Fallback HTML heading extraction for chapters still missing a title
        for idx in chapters.indices {
            if chapters[idx].title.isEmpty {
                chapters[idx].title = extractHeadingTitle(from: chapters[idx].fileURL) ?? "第 \(idx + 1) 章"
            }
        }

        if tocEntries.isEmpty {
            tocEntries = chapters.map {
                EPUBTOCEntry(id: "chap::\($0.index)", title: $0.title, chapterIndex: $0.index, fragment: nil)
            }
        }

        return EPUBBookPackage(
            title: packageTitle,
            chapters: chapters,
            toc: tocEntries,
            rootDirectory: rootDirectory
        )
    }

    // MARK: - Path & HTML Helpers

    private static func findOPFURL(in root: URL) -> URL? {
        let containerURL = root
            .appendingPathComponent("META-INF", isDirectory: true)
            .appendingPathComponent("container.xml")

        if let data = try? Data(contentsOf: containerURL) {
            let delegate = ContainerXMLDelegate()
            let parser = XMLParser(data: data)
            parser.delegate = delegate
            parser.parse()
            if let fullPath = delegate.rootFilePath,
               let resolved = resolveRelativeURL(href: fullPath, baseDir: root),
               FileManager.default.fileExists(atPath: resolved.path) {
                return resolved
            }
        }

        if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                if fileURL.pathExtension.lowercased() == "opf" {
                    return fileURL
                }
            }
        }
        return nil
    }

    private static func resolveRelativeURL(href: String, baseDir: URL) -> URL? {
        let cleanHref = href.split(separator: "#", maxSplits: 1).first.map(String.init) ?? href
        let decoded = cleanHref.removingPercentEncoding ?? cleanHref

        if let url = buildURL(relativePath: decoded, baseDir: baseDir),
           FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        if let rawURL = buildURL(relativePath: cleanHref, baseDir: baseDir),
           FileManager.default.fileExists(atPath: rawURL.path) {
            return rawURL
        }
        return URL(string: cleanHref, relativeTo: baseDir)?.standardizedFileURL
    }

    private static func buildURL(relativePath: String, baseDir: URL) -> URL? {
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/")
        return URL(fileURLWithPath: normalized, relativeTo: baseDir).standardizedFileURL
    }

    private static func matchChapter(
        src: String,
        baseDir: URL,
        chapters: [EPUBChapter]
    ) -> (chapterIndex: Int, fragment: String?)? {
        let parts = src.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let pathPart = String(parts[0])
        let fragment = parts.count > 1 ? String(parts[1]) : nil

        guard let targetURL = resolveRelativeURL(href: pathPart, baseDir: baseDir) else {
            return nil
        }
        let targetPath = targetURL.standardizedFileURL.path

        if let exact = chapters.firstIndex(where: { $0.fileURL.standardizedFileURL.path == targetPath }) {
            return (exact, fragment)
        }
        let targetName = targetURL.lastPathComponent
        if let byName = chapters.firstIndex(where: { $0.fileURL.lastPathComponent == targetName }) {
            return (byName, fragment)
        }
        return nil
    }

    private static func discoverFallbackHTMLFiles(in root: URL) -> [URL] {
        var urls: [URL] = []
        if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                let ext = fileURL.pathExtension.lowercased()
                if ["xhtml", "html", "htm"].contains(ext) {
                    urls.append(fileURL)
                }
            }
        }
        urls.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        let nonNav = urls.filter {
            let lower = $0.lastPathComponent.lowercased()
            return lower != "nav.xhtml" && lower != "nav.html" && lower != "toc.xhtml"
        }
        return nonNav.isEmpty ? urls : nonNav
    }

    private static func extractHeadingTitle(from fileURL: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        let snippetData = handle.readData(ofLength: 4096)
        guard let html = String(data: snippetData, encoding: .utf8)
                ?? String(data: snippetData, encoding: .isoLatin1) else {
            return nil
        }

        let patterns = [
            "<h1[^>]*>(.*?)</h1>",
            "<h2[^>]*>(.*?)</h2>",
            "<title[^>]*>(.*?)</title>"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let range = Range(match.range(at: 1), in: html) {
                let text = stripHTML(String(html[range]))
                if !text.isEmpty && text.count <= 80 {
                    return text
                }
            }
        }
        return nil
    }

    private static func extractNavLinks(from html: String) -> [(title: String, href: String)] {
        guard let regex = try? NSRegularExpression(
            pattern: "<a\\s+[^>]*href=[\"']([^\"']+)[\"'][^>]*>(.*?)</a>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else {
            return []
        }

        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        var results: [(title: String, href: String)] = []

        for match in matches {
            guard let hrefRange = Range(match.range(at: 1), in: html),
                  let titleRange = Range(match.range(at: 2), in: html) else {
                continue
            }
            let href = String(html[hrefRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let title = stripHTML(String(html[titleRange]))
            if !href.isEmpty && !title.isEmpty {
                results.append((title, href))
            }
        }
        return results
    }

    private static func stripHTML(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - XML Delegates

private final class ContainerXMLDelegate: NSObject, XMLParserDelegate {
    var rootFilePath: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.split(separator: ":").last.map(String.init)?.lowercased() ?? elementName.lowercased()
        if tag == "rootfile", let path = attributeDict["full-path"], !path.isEmpty {
            rootFilePath = path
        }
    }
}

private final class OPFDelegate: NSObject, XMLParserDelegate {
    var manifest: [String: (href: String, mediaType: String, properties: String)] = [:]
    var spineIds: [String] = []
    var spineTocId: String?
    var bookTitle: String?

    private var inTitle = false
    private var titleBuffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.split(separator: ":").last.map(String.init)?.lowercased() ?? elementName.lowercased()
        switch tag {
        case "title":
            inTitle = true
            titleBuffer = ""
        case "item":
            if let id = attributeDict["id"], let href = attributeDict["href"] {
                let mediaType = attributeDict["media-type"] ?? ""
                let props = attributeDict["properties"] ?? ""
                manifest[id] = (href, mediaType, props)
            }
        case "spine":
            if let toc = attributeDict["toc"], !toc.isEmpty {
                spineTocId = toc
            }
        case "itemref":
            let linear = (attributeDict["linear"] ?? "yes").lowercased()
            if linear != "no", let idref = attributeDict["idref"] {
                spineIds.append(idref)
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTitle {
            titleBuffer += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = elementName.split(separator: ":").last.map(String.init)?.lowercased() ?? elementName.lowercased()
        if tag == "title" {
            let cleaned = titleBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if bookTitle == nil && !cleaned.isEmpty {
                bookTitle = cleaned
            }
            inTitle = false
            titleBuffer = ""
        }
    }
}

private final class NCXDelegate: NSObject, XMLParserDelegate {
    var items: [(title: String, src: String)] = []

    private var inNavPoint = false
    private var inText = false
    private var textBuffer = ""
    private var currentTitle = ""
    private var currentSrc = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.split(separator: ":").last.map(String.init)?.lowercased() ?? elementName.lowercased()
        switch tag {
        case "navpoint":
            if inNavPoint && !currentTitle.isEmpty && !currentSrc.isEmpty {
                items.append((currentTitle, currentSrc))
            }
            inNavPoint = true
            currentTitle = ""
            currentSrc = ""
        case "text":
            if inNavPoint {
                inText = true
                textBuffer = ""
            }
        case "content":
            if inNavPoint, let src = attributeDict["src"], currentSrc.isEmpty {
                currentSrc = src
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText {
            textBuffer += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = elementName.split(separator: ":").last.map(String.init)?.lowercased() ?? elementName.lowercased()
        switch tag {
        case "text":
            if inText {
                let cleaned = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if currentTitle.isEmpty && !cleaned.isEmpty {
                    currentTitle = cleaned
                }
                inText = false
                textBuffer = ""
            }
        case "navpoint":
            if !currentTitle.isEmpty && !currentSrc.isEmpty {
                items.append((currentTitle, currentSrc))
                currentTitle = ""
                currentSrc = ""
            }
            inNavPoint = false
        default:
            break
        }
    }
}
