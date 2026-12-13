import Foundation

struct TextChapterItem: Identifiable, Equatable {
    let id: Int
    let title: String
    let bodyText: String
}

struct BookSearchHit: Identifiable, Equatable {
    let id = UUID()
    let chapterIndex: Int
    let chapterTitle: String
    let snippet: String
    let keyword: String
}

struct TextBookParser {
    // MARK: - Decode & Split TXT / FB2 / Extracted MOBI

    static func parse(fileURL: URL, bookTitle: String, isFB2: Bool) -> [TextChapterItem] {
        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else { return [] }
        let decoded = decodeAndCleanText(data: data)
        let normalized = isFB2 ? extractReadableFB2(decoded) : decoded
        return splitIntoChapters(normalized, bookTitle: bookTitle)
    }

    static func parseRawText(_ raw: String, bookTitle: String) -> [TextChapterItem] {
        let cleaned = cleanText(raw)
        return splitIntoChapters(cleaned, bookTitle: bookTitle)
    }

    static func decodeAndCleanText(data: Data) -> String {
        let raw = decodeRawString(data: data)
        return cleanText(raw)
    }

    private static func decodeRawString(data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        let gb18030 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        if let gb = String(data: data, encoding: gb18030) {
            return gb
        }
        let big5 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.big5.rawValue)
            )
        )
        if let b5 = String(data: data, encoding: big5) {
            return b5
        }
        if let utf16 = String(data: data, encoding: .utf16) {
            return utf16
        }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func cleanText(_ input: String) -> String {
        var text = input
        // Strip UTF-8 BOM & null/replacement control chars
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        text = text.replacingOccurrences(of: "\0", with: "")
        text = text.replacingOccurrences(of: "\u{FFFD}", with: "")
        text = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        // Collapse 3+ consecutive newlines into clean paragraph spacing
        text = text.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractReadableFB2(_ xml: String) -> String {
        var text = xml
        text = text.replacingOccurrences(of: "<binary[^>]*>.*?</binary>", with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</p>", with: "\n\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "</title>", with: "\n\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "<empty-line[^>]*/>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return cleanText(
            text
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&nbsp;", with: " ")
        )
    }

    static func splitIntoChapters(_ cleaned: String, bookTitle: String) -> [TextChapterItem] {
        guard !cleaned.isEmpty else { return [] }

        let pattern = "(?m)^\\s*(第[零一二三四五六七八九十百千万0-9〇两]+[章节回卷集部篇][^\\n]{0,45}|(?:序章|楔子|引子|尾声|番外|后记)[^\\n]{0,30}|Chapter\\s+\\d+[^\\n]{0,45}|(?:Prologue|Epilogue)[^\\n]{0,30})\\s*$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return chunkText(cleaned, baseTitle: bookTitle, startIndex: 0)
        }

        let nsText = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else {
            return chunkText(cleaned, baseTitle: bookTitle, startIndex: 0)
        }

        var result: [TextChapterItem] = []

        let firstLoc = matches[0].range.location
        if firstLoc > 0 {
            let preface = nsText.substring(to: firstLoc).trimmingCharacters(in: .whitespacesAndNewlines)
            if !preface.isEmpty {
                result.append(contentsOf: chunkText(preface, baseTitle: "序言 / 前文", startIndex: result.count))
            }
        }

        for i in 0..<matches.count {
            let matchRange = matches[i].range
            let title = nsText.substring(with: matchRange).trimmingCharacters(in: .whitespacesAndNewlines)
            let bodyStart = matchRange.location + matchRange.length
            let bodyEnd = (i + 1 < matches.count) ? matches[i + 1].range.location : nsText.length
            let bodyLen = max(0, bodyEnd - bodyStart)
            let body = nsText.substring(with: NSRange(location: bodyStart, length: bodyLen))
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if body.count > 14_000 {
                result.append(contentsOf: chunkText(body, baseTitle: title, startIndex: result.count))
            } else {
                result.append(TextChapterItem(id: result.count, title: title, bodyText: body))
            }
        }

        return result
    }

    private static func chunkText(_ text: String, baseTitle: String, startIndex: Int) -> [TextChapterItem] {
        let maxChars = 10_000
        if text.count <= maxChars {
            return [TextChapterItem(id: startIndex, title: baseTitle, bodyText: text)]
        }

        var chunks: [TextChapterItem] = []
        var currentStart = text.startIndex
        var part = 1

        while currentStart < text.endIndex {
            let remaining = text.distance(from: currentStart, to: text.endIndex)
            if remaining <= maxChars {
                let slice = String(text[currentStart..<text.endIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !slice.isEmpty {
                    let label = part == 1 ? baseTitle : "\(baseTitle)（\(part)）"
                    chunks.append(TextChapterItem(id: startIndex + chunks.count, title: label, bodyText: slice))
                }
                break
            }

            let approxEnd = text.index(currentStart, offsetBy: maxChars)
            let newlineBreak = text[currentStart..<approxEnd].lastIndex(of: "\n")
            let splitIndex = newlineBreak.map { text.index(after: $0) } ?? approxEnd

            let slice = String(text[currentStart..<splitIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !slice.isEmpty {
                let label = "\(baseTitle)（\(part)）"
                chunks.append(TextChapterItem(id: startIndex + chunks.count, title: label, bodyText: slice))
                part += 1
            }
            currentStart = splitIndex
        }
        return chunks
    }

    // MARK: - Build Clean HTML Document for UnifiedBookWebView

    static func buildHTMLDocument(chapter: TextChapterItem) -> String {
        let escapedTitle = escapeHTML(chapter.title)
        let paragraphs = chapter.bodyText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { "<p>\(escapeHTML($0))</p>" }
            .joined(separator: "\n")

        return """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
          <title>\(escapedTitle)</title>
        </head>
        <body>
          <article class="aura-article">
            <h1 class="aura-chapter-title">\(escapedTitle)</h1>
            \(paragraphs)
          </article>
        </body>
        </html>
        """
    }

    private static func escapeHTML(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: - Full-Book Instant Search

    static func searchTextChapters(_ chapters: [TextChapterItem], query: String) -> [BookSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var hits: [BookSearchHit] = []
        for chap in chapters {
            let text = chap.bodyText
            var searchRange = text.startIndex..<text.endIndex
            while let found = text.range(of: trimmed, options: .caseInsensitive, range: searchRange) {
                let snipStart = text.index(found.lowerBound, offsetBy: -24, limitedBy: text.startIndex) ?? text.startIndex
                let snipEnd = text.index(found.upperBound, offsetBy: 42, limitedBy: text.endIndex) ?? text.endIndex
                let snippet = String(text[snipStart..<snipEnd])
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespaces)
                hits.append(
                    BookSearchHit(
                        chapterIndex: chap.id,
                        chapterTitle: chap.title,
                        snippet: snippet,
                        keyword: trimmed
                    )
                )
                if hits.count >= 80 { return hits }
                searchRange = found.upperBound..<text.endIndex
            }
        }
        return hits
    }

    static func searchEPUBPackage(_ package: EPUBBookPackage, query: String) -> [BookSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var hits: [BookSearchHit] = []
        for chap in package.chapters {
            guard let raw = try? String(contentsOf: chap.fileURL, encoding: .utf8)
                    ?? String(contentsOf: chap.fileURL, encoding: .isoLatin1) else {
                continue
            }
            let plain = raw
                .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            var searchRange = plain.startIndex..<plain.endIndex
            while let found = plain.range(of: trimmed, options: .caseInsensitive, range: searchRange) {
                let snipStart = plain.index(found.lowerBound, offsetBy: -24, limitedBy: plain.startIndex) ?? plain.startIndex
                let snipEnd = plain.index(found.upperBound, offsetBy: 42, limitedBy: plain.endIndex) ?? plain.endIndex
                let snippet = String(plain[snipStart..<snipEnd]).trimmingCharacters(in: .whitespaces)
                hits.append(
                    BookSearchHit(
                        chapterIndex: chap.index,
                        chapterTitle: chap.title,
                        snippet: snippet,
                        keyword: trimmed
                    )
                )
                if hits.count >= 80 { return hits }
                searchRange = found.upperBound..<plain.endIndex
            }
        }
        return hits
    }
}
