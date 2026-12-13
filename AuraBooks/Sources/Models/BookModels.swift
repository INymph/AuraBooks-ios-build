import Foundation
import SwiftUI

// MARK: - Book Formats

enum BookFormatKind: String, Codable, CaseIterable, Hashable {
    case epub
    case pdf
    case mobi
    case azw3
    case txt
    case cbz
    case fb2
    case web
    case other

    var badgeText: String {
        switch self {
        case .epub: return "EPUB"
        case .pdf: return "PDF"
        case .mobi: return "MOBI"
        case .azw3: return "AZW3"
        case .txt: return "TXT"
        case .cbz: return "CBZ"
        case .fb2: return "FB2"
        case .web: return "网页"
        case .other: return "文件"
        }
    }

    var badgeColor: Color {
        switch self {
        case .epub: return Color(red: 0.43, green: 0.91, blue: 0.98)
        case .pdf: return Color(red: 0.98, green: 0.62, blue: 0.45)
        case .mobi, .azw3: return Color(red: 0.67, green: 0.55, blue: 0.99)
        case .txt: return Color(red: 0.58, green: 0.88, blue: 0.68)
        case .cbz, .fb2: return Color(red: 0.96, green: 0.80, blue: 0.52)
        case .web: return Color(red: 0.72, green: 0.82, blue: 0.96)
        case .other: return .white.opacity(0.75)
        }
    }

    var isDirectDownloadable: Bool {
        self != .web
    }

    static func detect(fromFilenameOrType string: String) -> BookFormatKind {
        let lower = string.lowercased()
        if lower.contains("epub") { return .epub }
        if lower.contains("pdf") { return .pdf }
        if lower.contains("azw3") { return .azw3 }
        if lower.contains("mobi") || lower.contains("mobipocket") { return .mobi }
        if lower.contains("cbz") { return .cbz }
        if lower.contains("fb2") || lower.contains("fictionbook") { return .fb2 }
        if lower.contains("txt") || lower.contains("text/plain") { return .txt }
        return .other
    }

    static func isEbookExtension(_ ext: String) -> Bool {
        let clean = ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return ["epub", "pdf", "mobi", "azw3", "txt", "cbz", "fb2"].contains(clean)
    }
}

// MARK: - Download Link & Book Item

struct BookDownloadLink: Identifiable, Hashable {
    let id: String
    let format: BookFormatKind
    let url: URL
    let label: String
    let fileSizeLabel: String?

    init(format: BookFormatKind, url: URL, label: String? = nil, fileSizeLabel: String? = nil) {
        self.id = "\(format.rawValue)::\(url.absoluteString)"
        self.format = format
        self.url = url
        self.label = label ?? format.badgeText
        self.fileSizeLabel = fileSizeLabel
    }
}

struct BookItem: Identifiable, Hashable {
    let id: String
    let title: String
    let author: String
    let summary: String
    let coverURL: URL?
    let links: [BookDownloadLink]
    let sourceName: String
    let language: String?
    let year: String?
    let popularityNote: String?
    let archiveIdentifier: String?
    let wikisourceTitle: String?

    init(
        id: String,
        title: String,
        author: String,
        summary: String,
        coverURL: URL?,
        links: [BookDownloadLink],
        sourceName: String,
        language: String?,
        year: String?,
        popularityNote: String?,
        archiveIdentifier: String? = nil,
        wikisourceTitle: String? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.summary = summary
        self.coverURL = coverURL
        self.links = links
        self.sourceName = sourceName
        self.language = language
        self.year = year
        self.popularityNote = popularityNote
        self.archiveIdentifier = archiveIdentifier
        self.wikisourceTitle = wikisourceTitle
    }

    var primaryDownloadLink: BookDownloadLink? {
        links.first(where: { $0.format == .epub })
            ?? links.first(where: { $0.format == .pdf })
            ?? links.first(where: { $0.format.isDirectDownloadable })
    }
}

// MARK: - Custom Web Search Engine Item

struct WebSearchEngineItem: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var urlTemplate: String
    var iconSystemName: String
    var subtitle: String
    var isEnabled: Bool
    var isPinned: Bool

    init(
        id: UUID = UUID(),
        name: String,
        urlTemplate: String,
        iconSystemName: String = "globe",
        subtitle: String = "自定义网页检索",
        isEnabled: Bool = true,
        isPinned: Bool = true
    ) {
        self.id = id
        self.name = name
        self.urlTemplate = urlTemplate
        self.iconSystemName = iconSystemName
        self.subtitle = subtitle
        self.isEnabled = isEnabled
        self.isPinned = isPinned
    }

    func buildSearchURL(for rawQuery: String) -> URL? {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let template = urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !template.isEmpty else { return nil }

        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed

        if template.contains("{q}") {
            let final = template.replacingOccurrences(of: "{q}", with: encoded)
            return URL(string: final)
        }
        if template.contains("%s") {
            let final = template.replacingOccurrences(of: "%s", with: encoded)
            return URL(string: final)
        }

        if trimmed.isEmpty {
            return URL(string: template)
        }

        if template.hasSuffix("=") || template.hasSuffix("/") {
            return URL(string: template + encoded)
        }
        if let url = URL(string: template) {
            return url
        }
        return nil
    }
}

// MARK: - Custom OPDS Feed Item

struct OPDSSourceItem: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var feedURL: String
    var searchTemplate: String
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        name: String,
        feedURL: String,
        searchTemplate: String = "",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.feedURL = feedURL
        self.searchTemplate = searchTemplate
        self.isEnabled = isEnabled
    }
}

// MARK: - Downloaded Local Book

struct DownloadedBook: Codable, Identifiable, Equatable {
    let id: UUID
    let title: String
    let author: String
    let format: String
    let fileName: String
    let fileSizeBytes: Int64
    let addedAt: Date
    let sourceName: String
    let coverURLString: String?
    var tags: [String]

    enum CodingKeys: String, CodingKey {
        case id, title, author, format, fileName, fileSizeBytes, addedAt, sourceName, coverURLString, tags
    }

    init(
        id: UUID,
        title: String,
        author: String,
        format: String,
        fileName: String,
        fileSizeBytes: Int64,
        addedAt: Date,
        sourceName: String,
        coverURLString: String?,
        tags: [String] = []
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.format = format
        self.fileName = fileName
        self.fileSizeBytes = fileSizeBytes
        self.addedAt = addedAt
        self.sourceName = sourceName
        self.coverURLString = coverURLString
        self.tags = tags
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        author = try c.decode(String.self, forKey: .author)
        format = try c.decode(String.self, forKey: .format)
        fileName = try c.decode(String.self, forKey: .fileName)
        fileSizeBytes = try c.decode(Int64.self, forKey: .fileSizeBytes)
        addedAt = try c.decode(Date.self, forKey: .addedAt)
        sourceName = try c.decode(String.self, forKey: .sourceName)
        coverURLString = try c.decodeIfPresent(String.self, forKey: .coverURLString)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
    }

    var fileURL: URL {
        DownloadManager.bookshelfDirectory.appendingPathComponent(fileName)
    }

    var coverURL: URL? {
        guard let coverURLString else { return nil }
        return URL(string: coverURLString)
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var formatKind: BookFormatKind {
        BookFormatKind.detect(fromFilenameOrType: format)
    }
}

// MARK: - Reader Annotations & Bookmarks

struct ReaderAnnotation: Codable, Identifiable, Equatable {
    let id: UUID
    let bookId: UUID
    let chapterIndex: Int
    let chapterTitle: String
    let quote: String
    var note: String
    var colorHex: String
    var style: String // "highlight" or "underline"
    let createdAt: Date

    init(
        id: UUID = UUID(),
        bookId: UUID,
        chapterIndex: Int,
        chapterTitle: String,
        quote: String,
        note: String = "",
        colorHex: String = "#FDE047",
        style: String = "highlight",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.bookId = bookId
        self.chapterIndex = chapterIndex
        self.chapterTitle = chapterTitle
        self.quote = quote
        self.note = note
        self.colorHex = colorHex
        self.style = style
        self.createdAt = createdAt
    }
}

struct ReaderBookmark: Codable, Identifiable, Equatable {
    let id: UUID
    let bookId: UUID
    let chapterIndex: Int
    let scrollRatio: Double
    let chapterTitle: String
    let excerpt: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        bookId: UUID,
        chapterIndex: Int,
        scrollRatio: Double,
        chapterTitle: String,
        excerpt: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.bookId = bookId
        self.chapterIndex = chapterIndex
        self.scrollRatio = scrollRatio
        self.chapterTitle = chapterTitle
        self.excerpt = excerpt
        self.createdAt = createdAt
    }
}
