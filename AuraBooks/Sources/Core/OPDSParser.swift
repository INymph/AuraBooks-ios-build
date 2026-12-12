import Foundation

final class OPDSParser: NSObject, XMLParserDelegate {
    private let baseURL: URL
    private let sourceName: String

    private var entries: [BookItem] = []
    private var inEntry = false
    private var inAuthor = false
    private var currentElement = ""
    private var textBuffer = ""

    private var entryId = ""
    private var entryTitle = ""
    private var entryAuthors: [String] = []
    private var entrySummary = ""
    private var entryPublished = ""
    private var entryContentText = ""
    private var entryCoverURL: URL?
    private var entryLinks: [BookDownloadLink] = []

    private init(baseURL: URL, sourceName: String) {
        self.baseURL = baseURL
        self.sourceName = sourceName
    }

    static func parse(data: Data, baseURL: URL, sourceName: String) -> [BookItem] {
        let delegate = OPDSParser(baseURL: baseURL, sourceName: sourceName)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.parse()
        return delegate.entries
    }

    // MARK: - XMLParserDelegate

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = localTag(elementName)
        currentElement = tag
        textBuffer = ""

        if tag == "entry" {
            inEntry = true
            inAuthor = false
            entryId = ""
            entryTitle = ""
            entryAuthors = []
            entrySummary = ""
            entryPublished = ""
            entryContentText = ""
            entryCoverURL = nil
            entryLinks = []
            return
        }

        guard inEntry else { return }

        if tag == "author" {
            inAuthor = true
            return
        }

        if tag == "link" {
            handleLink(attributes: attributeDict)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inEntry else { return }
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = localTag(elementName)
        guard inEntry else { return }

        let cleaned = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        switch tag {
        case "id":
            if !cleaned.isEmpty { entryId = cleaned }
        case "title":
            if !cleaned.isEmpty { entryTitle = stripHTML(cleaned) }
        case "name":
            if inAuthor, !cleaned.isEmpty {
                entryAuthors.append(cleaned)
            }
        case "author":
            inAuthor = false
        case "summary":
            if !cleaned.isEmpty, entrySummary.isEmpty {
                entrySummary = stripHTML(cleaned)
            }
        case "content":
            if !cleaned.isEmpty {
                let text = stripHTML(cleaned)
                if entryContentText.isEmpty { entryContentText = text }
                if entrySummary.isEmpty { entrySummary = text }
            }
        case "published", "updated", "issued":
            if !cleaned.isEmpty, entryPublished.isEmpty {
                entryPublished = String(cleaned.prefix(4))
            }
        case "entry":
            finalizeEntry()
            inEntry = false
        default:
            break
        }

        textBuffer = ""
        currentElement = ""
    }

    private func handleLink(attributes: [String: String]) {
        guard let href = attributes["href"], !href.isEmpty else { return }
        // Ignore inline base64 data URIs to avoid invalid URL overhead
        if href.lowercased().hasPrefix("data:") { return }

        guard let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL else {
            return
        }

        let rel = (attributes["rel"] ?? "").lowercased()
        let type = (attributes["type"] ?? "").lowercased()

        if rel.contains("image") || rel.contains("thumbnail") || type.hasPrefix("image/") {
            if entryCoverURL == nil || rel.contains("image") {
                entryCoverURL = resolved
            }
            return
        }

        let isAcquisition = rel.contains("acquisition")
            || type.contains("epub")
            || type.contains("pdf")
            || type.contains("mobipocket")
            || BookFormatKind.isEbookExtension(resolved.pathExtension)

        if isAcquisition {
            let hint = !type.isEmpty ? type : resolved.pathExtension
            let format = BookFormatKind.detect(fromFilenameOrType: hint)
            if format != .other || rel.contains("acquisition") {
                let link = BookDownloadLink(format: format, url: resolved, label: format.badgeText)
                if !entryLinks.contains(where: { $0.id == link.id }) {
                    entryLinks.append(link)
                }
            }
        }
    }

    private func finalizeEntry() {
        let cleanTitle = entryTitle
            .replacingOccurrences(of: " (Chinese)", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }

        // Synthesize direct Gutenberg EPUB/TXT/Cover URLs when OPDS entry references gutenberg.org/ebooks/<id>
        var links = entryLinks
        var cover = entryCoverURL
        if let pgId = extractGutenbergId(from: entryId) {
            if links.isEmpty {
                if let epubURL = URL(string: "https://www.gutenberg.org/ebooks/\(pgId).epub3.images") {
                    links.append(BookDownloadLink(format: .epub, url: epubURL, label: "EPUB"))
                }
                if let txtURL = URL(string: "https://www.gutenberg.org/cache/epub/\(pgId)/pg\(pgId).txt") {
                    links.append(BookDownloadLink(format: .txt, url: txtURL, label: "TXT"))
                }
            }
            if cover == nil {
                cover = URL(string: "https://www.gutenberg.org/cache/epub/\(pgId)/pg\(pgId).cover.medium.jpg")
            }
        }

        let fallbackAuthor = !entryContentText.isEmpty && entryContentText.count <= 60 ? entryContentText : "未知作者"
        let authorText = entryAuthors.isEmpty ? fallbackAuthor : entryAuthors.joined(separator: ", ")
        let uid = entryId.isEmpty ? "\(sourceName)::\(cleanTitle)::\(authorText)" : "\(sourceName)::\(entryId)"

        let item = BookItem(
            id: uid,
            title: cleanTitle,
            author: authorText,
            summary: entrySummary.isEmpty ? "来自 \(sourceName) 开放书库。" : entrySummary,
            coverURL: cover,
            links: links,
            sourceName: sourceName,
            language: sourceName.contains("中文") ? "ZH" : nil,
            year: entryPublished.isEmpty ? nil : entryPublished,
            popularityNote: nil
        )
        entries.append(item)
    }

    private func extractGutenbergId(from rawId: String) -> String? {
        guard rawId.contains("gutenberg.org/ebooks/") else { return nil }
        guard let regex = try? NSRegularExpression(pattern: "ebooks/(\\d+)") else { return nil }
        let ns = rawId as NSString
        guard let match = regex.firstMatch(in: rawId, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private func localTag(_ raw: String) -> String {
        if let idx = raw.lastIndex(of: ":") {
            return String(raw[raw.index(after: idx)...]).lowercased()
        }
        return raw.lowercased()
    }

    private func stripHTML(_ input: String) -> String {
        input
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
