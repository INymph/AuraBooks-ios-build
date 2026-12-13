import Foundation
import UIKit
import CoreText

// MARK: - Structured Content Blocks

enum ChapterContentBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(text: String)
    case image(url: URL)
}

// MARK: - Fast Pure-Swift EPUB & Text Block Parser

struct EPUBBlockParser {
    static func parseBlocks(from chapterURL: URL) -> [ChapterContentBlock] {
        guard let data = try? Data(contentsOf: chapterURL, options: .mappedIfSafe) else {
            return []
        }
        let html = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        guard !html.isEmpty else { return [] }
        return parseHTML(html, baseDirectory: chapterURL.deletingLastPathComponent())
    }

    static func parseBlocks(from textChapter: TextChapterItem) -> [ChapterContentBlock] {
        var blocks: [ChapterContentBlock] = [
            .heading(level: 1, text: textChapter.title)
        ]
        let paragraphs = textChapter.bodyText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        for p in paragraphs {
            blocks.append(.paragraph(text: p))
        }
        return blocks
    }

    static func plainText(from blocks: [ChapterContentBlock]) -> String {
        blocks.compactMap { block in
            switch block {
            case .heading(_, let t), .paragraph(let t): return t
            case .image: return nil
            }
        }.joined(separator: "\n\n")
    }

    static func parseHTML(_ rawHTML: String, baseDirectory: URL) -> [ChapterContentBlock] {
        var work = rawHTML
        // Extract <body>...</body> when present
        if let bodyRange = work.range(of: "<body[^>]*>([\\s\\S]*?)</body>", options: [.regularExpression, .caseInsensitive]) {
            work = String(work[bodyRange])
        }
        // Remove <head>, <script>, <style>
        work = work.replacingOccurrences(of: "<(head|script|style)[^>]*>[\\s\\S]*?</\\1>", with: "", options: [.regularExpression, .caseInsensitive])

        // Replace <img> and SVG <image> tags with unique token markers so document order is preserved
        let imgPattern = "<(?:img|image)\\b[^>]*?(?:src|href|xlink:href)\\s*=\\s*[\"']([^\"']+)[\"'][^>]*?/?>"
        if let imgRegex = try? NSRegularExpression(pattern: imgPattern, options: [.caseInsensitive]) {
            let ns = work as NSString
            let matches = imgRegex.matches(in: work, range: NSRange(location: 0, length: ns.length))
            var rebuilt = ""
            var lastLoc = 0
            for m in matches {
                let prefixRange = NSRange(location: lastLoc, length: m.range.location - lastLoc)
                rebuilt += ns.substring(with: prefixRange)
                let src = ns.substring(with: m.range(at: 1))
                rebuilt += "\n@@AURA_IMG::\(src)@@\n"
                lastLoc = m.range.location + m.range.length
            }
            if lastLoc < ns.length {
                rebuilt += ns.substring(from: lastLoc)
            }
            work = rebuilt
        }

        // Convert headings into tagged lines
        for lvl in 1...4 {
            let pat = "<h\(lvl)[^>]*>([\\s\\S]*?)</h\(lvl)>"
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                let ns = work as NSString
                let matches = rx.matches(in: work, range: NSRange(location: 0, length: ns.length))
                var out = ""
                var last = 0
                for m in matches {
                    out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                    let inner = stripTagsAndDecode(ns.substring(with: m.range(at: 1)))
                    if !inner.isEmpty {
                        out += "\n@@AURA_H\(lvl)::\(inner)@@\n"
                    }
                    last = m.range.location + m.range.length
                }
                if last < ns.length {
                    out += ns.substring(from: last)
                }
                work = out
            }
        }

        // Break paragraphs on block tags
        work = work.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        work = work.replacingOccurrences(of: "</(p|div|li|blockquote|section|tr)>", with: "\n", options: [.regularExpression, .caseInsensitive])

        let stripped = stripTagsAndDecode(work)
        let lines = stripped.components(separatedBy: .newlines)

        var blocks: [ChapterContentBlock] = []
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("@@AURA_IMG::") && line.hasSuffix("@@") {
                let src = String(line.dropFirst(12).dropLast(2))
                if let resolved = resolveImageURL(src: src, baseDirectory: baseDirectory) {
                    blocks.append(.image(url: resolved))
                }
            } else if line.hasPrefix("@@AURA_H") && line.hasSuffix("@@") {
                let levelChar = line.dropFirst(8).first ?? "2"
                let level = Int(String(levelChar)) ?? 2
                if let sepRange = line.range(of: "::") {
                    let headingText = String(line[sepRange.upperBound..<line.index(line.endIndex, offsetBy: -2)])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !headingText.isEmpty {
                        blocks.append(.heading(level: level, text: headingText))
                    }
                }
            } else {
                blocks.append(.paragraph(text: line))
            }
        }
        return blocks
    }

    private static func resolveImageURL(src: String, baseDirectory: URL) -> URL? {
        let decoded = src.removingPercentEncoding ?? src
        let candidate = URL(fileURLWithPath: decoded, relativeTo: baseDirectory).standardizedFileURL
        if FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        let rawCandidate = URL(fileURLWithPath: src, relativeTo: baseDirectory).standardizedFileURL
        return FileManager.default.fileExists(atPath: rawCandidate.path) ? rawCandidate : nil
    }

    private static func stripTagsAndDecode(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = s
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&rdquo;", with: "”")
            .replacingOccurrences(of: "&lsquo;", with: "‘")
            .replacingOccurrences(of: "&rsquo;", with: "’")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&hellip;", with: "…")

        // Decode numeric HTML entities &#123; / &#x1F;
        if let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);") {
            let ns = s as NSString
            let matches = regex.matches(in: s, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                var out = ""
                var last = 0
                for m in matches {
                    out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                    let token = ns.substring(with: m.range(at: 1))
                    let codePoint: UInt32? = token.lowercased().hasPrefix("x")
                        ? UInt32(token.dropFirst(), radix: 16)
                        : UInt32(token, radix: 10)
                    if let cp = codePoint, let scalar = UnicodeScalar(cp) {
                        out.append(Character(scalar))
                    } else {
                        out += ns.substring(with: m.range)
                    }
                    last = m.range.location + m.range.length
                }
                if last < ns.length {
                    out += ns.substring(from: last)
                }
                s = out
            }
        }
        return s
    }
}

// MARK: - Immutable Layout Snapshot & Paginated Page Model

struct ReaderLayoutConfig: Equatable {
    let bodyFont: UIFont
    let headingFont: UIFont
    let fontSize: CGFloat
    let lineHeight: CGFloat
    let paragraphSpacing: CGFloat
    let letterSpacing: CGFloat
    let firstLineIndent: CGFloat
    let justifyText: Bool
    let marginTop: CGFloat
    let marginBottom: CGFloat
    let marginLeft: CGFloat
    let marginRight: CGFloat
    let textColor: UIColor
    let backgroundColor: UIColor
    let accentColor: UIColor
    let pageSize: CGSize
    let showStatusFooter: Bool

    /// Guarantees a valid >= 40x60 pt text frame even with extreme user margins
    var clampedMargins: (top: CGFloat, bottom: CGFloat, left: CGFloat, right: CGFloat) {
        let w = max(pageSize.width, 120)
        let h = max(pageSize.height, 160)

        var l = max(0, marginLeft)
        var r = max(0, marginRight)
        if l + r > w - 40 {
            let scale = (w - 40) / max(l + r, 1)
            l *= scale
            r *= scale
        }

        var t = max(0, marginTop)
        var b = max(0, marginBottom)
        if t + b > h - 60 {
            let scale = (h - 60) / max(t + b, 1)
            t *= scale
            b *= scale
        }
        return (t, b, l, r)
    }

    var textRect: CGRect {
        let m = clampedMargins
        let w = max(40, pageSize.width - m.left - m.right)
        let h = max(60, pageSize.height - m.top - m.bottom)
        return CGRect(x: m.left, y: m.top, width: w, height: h)
    }

    @MainActor
    static func from(settings: ReaderSettingsStore, pageSize: CGSize) -> ReaderLayoutConfig {
        let size = CGFloat(settings.fontSize)
        let bodyFont = settings.resolvedUIFont(size: size, weight: settings.fontWeight)
        let headingFont = settings.resolvedUIFont(size: size + 5, weight: max(settings.fontWeight, 600))
        return ReaderLayoutConfig(
            bodyFont: bodyFont,
            headingFont: headingFont,
            fontSize: size,
            lineHeight: CGFloat(settings.lineHeight),
            paragraphSpacing: CGFloat(settings.paragraphSpacing),
            letterSpacing: CGFloat(settings.letterSpacing),
            firstLineIndent: CGFloat(settings.firstLineIndent),
            justifyText: settings.justifyText,
            marginTop: CGFloat(settings.marginTop),
            marginBottom: CGFloat(settings.marginBottom),
            marginLeft: CGFloat(settings.marginLeft),
            marginRight: CGFloat(settings.marginRight),
            textColor: UIColor(settings.effectiveTextColor),
            backgroundColor: UIColor(settings.effectiveBackgroundColor),
            accentColor: UIColor(settings.effectiveAccentColor),
            pageSize: pageSize,
            showStatusFooter: settings.showStatusFooter
        )
    }
}

struct PaginatedPage: Identifiable, Equatable {
    let id: String
    let chapterIndex: Int
    let pageIndex: Int
    let totalPagesInChapter: Int
    let charOffsetInChapter: Int
    let charLength: Int
    let attributedText: NSAttributedString
    let plainText: String
    let imageURL: URL?

    static func == (lhs: PaginatedPage, rhs: PaginatedPage) -> Bool {
        lhs.id == rhs.id && lhs.totalPagesInChapter == rhs.totalPagesInChapter && lhs.charOffsetInChapter == rhs.charOffsetInChapter && lhs.charLength == rhs.charLength
    }
}

// MARK: - CoreText CTFramesetter Paginator

struct NativeCoreTextPaginator {
    static func paginate(
        blocks: [ChapterContentBlock],
        chapterIndex: Int,
        config: ReaderLayoutConfig
    ) -> [PaginatedPage] {
        var rawPages: [(attr: NSAttributedString, offset: Int, len: Int, imageURL: URL?)] = []
        let textBuffer = NSMutableAttributedString()
        var globalCharOffset = 0

        func flushTextBuffer() {
            guard textBuffer.length > 0 else { return }
            let slices = sliceAttributedText(textBuffer, config: config)
            for slice in slices {
                let sub = textBuffer.attributedSubstring(from: slice)
                rawPages.append((sub, globalCharOffset + slice.location, slice.length, nil))
            }
            globalCharOffset += textBuffer.length
            textBuffer.setAttributedString(NSAttributedString())
        }

        for block in blocks {
            switch block {
            case .heading(let level, let text):
                if textBuffer.length > 0 {
                    textBuffer.append(NSAttributedString(string: "\n"))
                }
                let attr = buildHeadingAttributed(text: text, level: level, config: config)
                textBuffer.append(attr)

            case .paragraph(let text):
                let attr = buildParagraphAttributed(text: text, config: config)
                textBuffer.append(attr)

            case .image(let url):
                flushTextBuffer()
                rawPages.append((NSAttributedString(), globalCharOffset, 0, url))
            }
        }
        flushTextBuffer()

        if rawPages.isEmpty {
            let emptyAttr = buildParagraphAttributed(text: "（本章节暂无正文内容）", config: config)
            rawPages.append((emptyAttr, 0, emptyAttr.length, nil))
        }

        let total = rawPages.count
        return rawPages.enumerated().map { idx, entry in
            PaginatedPage(
                id: "\(chapterIndex)_\(idx)",
                chapterIndex: chapterIndex,
                pageIndex: idx,
                totalPagesInChapter: total,
                charOffsetInChapter: entry.offset,
                charLength: entry.len,
                attributedText: entry.attr,
                plainText: entry.attr.string,
                imageURL: entry.imageURL
            )
        }
    }

    static func findPageIndex(containing charOffset: Int, in pages: [PaginatedPage]) -> Int {
        guard !pages.isEmpty else { return 0 }
        for (i, page) in pages.enumerated() {
            let end = page.charOffsetInChapter + max(page.charLength, 1)
            if charOffset < end {
                return i
            }
        }
        return pages.count - 1
    }

    static func findPageIndex(matching keyword: String, in pages: [PaginatedPage]) -> Int? {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for (i, page) in pages.enumerated() {
            if page.plainText.range(of: trimmed, options: .caseInsensitive) != nil {
                return i
            }
        }
        let probe = String(trimmed.prefix(16))
        for (i, page) in pages.enumerated() {
            if page.plainText.range(of: probe, options: .caseInsensitive) != nil {
                return i
            }
        }
        return nil
    }

    // MARK: - CoreText Frame Splitting

    private static func sliceAttributedText(_ full: NSAttributedString, config: ReaderLayoutConfig) -> [NSRange] {
        guard full.length > 0 else { return [] }
        let framesetter = CTFramesetterCreateWithAttributedString(full as CFAttributedString)
        // Reserve 4pt bottom slack so UITextView never clips the final line
        let boxSize = CGSize(
            width: max(40, config.textRect.width),
            height: max(56, config.textRect.height - 4)
        )
        let path = CGPath(rect: CGRect(origin: .zero, size: boxSize), transform: nil)

        var ranges: [NSRange] = []
        var location = 0
        let totalLength = full.length

        while location < totalLength {
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: location, length: 0), path, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            let step = max(1, visible.length)
            let clampedLen = min(step, totalLength - location)
            ranges.append(NSRange(location: location, length: clampedLen))
            location += clampedLen
        }
        return ranges
    }

    private static func buildHeadingAttributed(text: String, level: Int, config: ReaderLayoutConfig) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        let hFontSize = level <= 1 ? config.fontSize + 5 : config.fontSize + 2
        let lh = hFontSize * 1.4
        style.minimumLineHeight = lh
        style.maximumLineHeight = lh
        style.paragraphSpacing = config.paragraphSpacing + 6
        style.paragraphSpacingBefore = 8
        style.alignment = .natural

        let font = UIFont(descriptor: config.headingFont.fontDescriptor, size: hFontSize)
        return NSAttributedString(
            string: text + "\n",
            attributes: [
                .font: font,
                .foregroundColor: config.textColor,
                .paragraphStyle: style,
                .kern: config.letterSpacing
            ]
        )
    }

    private static func buildParagraphAttributed(text: String, config: ReaderLayoutConfig) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        let exactLineHeight = config.fontSize * config.lineHeight
        style.minimumLineHeight = exactLineHeight
        style.maximumLineHeight = exactLineHeight
        style.paragraphSpacing = config.paragraphSpacing
        style.firstLineHeadIndent = config.fontSize * config.firstLineIndent
        style.alignment = config.justifyText ? .justified : .natural
        style.lineBreakMode = .byWordWrapping

        return NSAttributedString(
            string: text + "\n",
            attributes: [
                .font: config.bodyFont,
                .foregroundColor: config.textColor,
                .paragraphStyle: style,
                .kern: config.letterSpacing
            ]
        )
    }
}
