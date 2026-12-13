import Foundation
import SQLite3
import SwiftUI

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// MARK: - Thread-Safe Native SQLite3 Storage

final class ReaderDatabase: @unchecked Sendable {
    static let shared = ReaderDatabase()

    private let queue = DispatchQueue(label: "dev.aurabooks.sqlite", qos: .utility)
    private var db: OpaquePointer?

    private init() {
        let dbURL = DownloadManager.documentsDirectory.appendingPathComponent("aurabooks_reader.sqlite")
        queue.sync {
            if sqlite3_open_v2(
                dbURL.path,
                &db,
                SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
                nil
            ) == SQLITE_OK {
                createTables()
            }
        }
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private func createTables() {
        let sql = """
        CREATE TABLE IF NOT EXISTS annotations (
            id TEXT PRIMARY KEY,
            book_id TEXT NOT NULL,
            chapter_index INTEGER NOT NULL,
            chapter_title TEXT NOT NULL,
            quote TEXT NOT NULL,
            note TEXT NOT NULL,
            color_hex TEXT NOT NULL,
            style TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_annotations_book ON annotations(book_id);

        CREATE TABLE IF NOT EXISTS bookmarks (
            id TEXT PRIMARY KEY,
            book_id TEXT NOT NULL,
            chapter_index INTEGER NOT NULL,
            scroll_ratio REAL NOT NULL,
            chapter_title TEXT NOT NULL,
            excerpt TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_bookmarks_book ON bookmarks(book_id);

        CREATE TABLE IF NOT EXISTS reading_progress (
            book_id TEXT PRIMARY KEY,
            chapter_index INTEGER NOT NULL,
            scroll_ratio REAL NOT NULL,
            total_chapters INTEGER NOT NULL,
            chapter_title TEXT NOT NULL,
            updated_at REAL NOT NULL
        );
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    // MARK: - Annotations

    func fetchAnnotations(bookId: UUID? = nil) -> [ReaderAnnotation] {
        queue.sync {
            guard let db else { return [] }
            let query = bookId == nil
                ? "SELECT id, book_id, chapter_index, chapter_title, quote, note, color_hex, style, created_at FROM annotations ORDER BY created_at DESC;"
                : "SELECT id, book_id, chapter_index, chapter_title, quote, note, color_hex, style, created_at FROM annotations WHERE book_id = ? ORDER BY created_at DESC;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            if let bookId {
                sqlite3_bind_text(stmt, 1, bookId.uuidString, -1, SQLITE_TRANSIENT)
            }

            var items: [ReaderAnnotation] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let idStr = colText(stmt, 0),
                      let bidStr = colText(stmt, 1),
                      let id = UUID(uuidString: idStr),
                      let bid = UUID(uuidString: bidStr) else { continue }
                let chapIdx = Int(sqlite3_column_int(stmt, 2))
                let chapTitle = colText(stmt, 3) ?? ""
                let quote = colText(stmt, 4) ?? ""
                let note = colText(stmt, 5) ?? ""
                let colorHex = colText(stmt, 6) ?? "#FDE047"
                let style = colText(stmt, 7) ?? "highlight"
                let ts = sqlite3_column_double(stmt, 8)
                items.append(
                    ReaderAnnotation(
                        id: id,
                        bookId: bid,
                        chapterIndex: chapIdx,
                        chapterTitle: chapTitle,
                        quote: quote,
                        note: note,
                        colorHex: colorHex,
                        style: style,
                        createdAt: Date(timeIntervalSince1970: ts)
                    )
                )
            }
            return items
        }
    }

    func upsertAnnotation(_ item: ReaderAnnotation) {
        queue.async { [weak self] in
            guard let db = self?.db else { return }
            let sql = """
            INSERT OR REPLACE INTO annotations (id, book_id, chapter_index, chapter_title, quote, note, color_hex, style, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, item.bookId.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 3, Int32(item.chapterIndex))
            sqlite3_bind_text(stmt, 4, item.chapterTitle, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, item.quote, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 6, item.note, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 7, item.colorHex, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 8, item.style, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 9, item.createdAt.timeIntervalSince1970)
            sqlite3_step(stmt)
        }
    }

    func deleteAnnotation(id: UUID) {
        queue.async { [weak self] in
            guard let db = self?.db else { return }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM annotations WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
        }
    }

    // MARK: - Bookmarks

    func fetchBookmarks(bookId: UUID? = nil) -> [ReaderBookmark] {
        queue.sync {
            guard let db else { return [] }
            let query = bookId == nil
                ? "SELECT id, book_id, chapter_index, scroll_ratio, chapter_title, excerpt, created_at FROM bookmarks ORDER BY created_at DESC;"
                : "SELECT id, book_id, chapter_index, scroll_ratio, chapter_title, excerpt, created_at FROM bookmarks WHERE book_id = ? ORDER BY created_at DESC;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            if let bookId {
                sqlite3_bind_text(stmt, 1, bookId.uuidString, -1, SQLITE_TRANSIENT)
            }

            var items: [ReaderBookmark] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let idStr = colText(stmt, 0),
                      let bidStr = colText(stmt, 1),
                      let id = UUID(uuidString: idStr),
                      let bid = UUID(uuidString: bidStr) else { continue }
                let chapIdx = Int(sqlite3_column_int(stmt, 2))
                let ratio = sqlite3_column_double(stmt, 3)
                let chapTitle = colText(stmt, 4) ?? ""
                let excerpt = colText(stmt, 5) ?? ""
                let ts = sqlite3_column_double(stmt, 6)
                items.append(
                    ReaderBookmark(
                        id: id,
                        bookId: bid,
                        chapterIndex: chapIdx,
                        scrollRatio: ratio,
                        chapterTitle: chapTitle,
                        excerpt: excerpt,
                        createdAt: Date(timeIntervalSince1970: ts)
                    )
                )
            }
            return items
        }
    }

    func insertBookmark(_ item: ReaderBookmark) {
        queue.async { [weak self] in
            guard let db = self?.db else { return }
            let sql = """
            INSERT OR REPLACE INTO bookmarks (id, book_id, chapter_index, scroll_ratio, chapter_title, excerpt, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, item.bookId.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 3, Int32(item.chapterIndex))
            sqlite3_bind_double(stmt, 4, item.scrollRatio)
            sqlite3_bind_text(stmt, 5, item.chapterTitle, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 6, item.excerpt, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 7, item.createdAt.timeIntervalSince1970)
            sqlite3_step(stmt)
        }
    }

    func deleteBookmark(id: UUID) {
        queue.async { [weak self] in
            guard let db = self?.db else { return }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM bookmarks WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
        }
    }

    // MARK: - Reading Progress Sync Helpers

    func fetchAllProgress() -> [BookReadingProgress] {
        queue.sync {
            guard let db else { return [] }
            let query = "SELECT book_id, chapter_index, scroll_ratio, total_chapters, chapter_title, updated_at FROM reading_progress;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            var items: [BookReadingProgress] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let bidStr = colText(stmt, 0), let bid = UUID(uuidString: bidStr) else { continue }
                items.append(
                    BookReadingProgress(
                        bookId: bid,
                        chapterIndex: Int(sqlite3_column_int(stmt, 1)),
                        scrollRatio: sqlite3_column_double(stmt, 2),
                        totalChapters: Int(sqlite3_column_int(stmt, 3)),
                        chapterTitle: colText(stmt, 4) ?? "",
                        updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))
                    )
                )
            }
            return items
        }
    }

    func upsertProgress(_ record: BookReadingProgress) {
        queue.async { [weak self] in
            guard let db = self?.db else { return }
            let sql = """
            INSERT OR REPLACE INTO reading_progress (book_id, chapter_index, scroll_ratio, total_chapters, chapter_title, updated_at)
            VALUES (?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, record.bookId.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 2, Int32(record.chapterIndex))
            sqlite3_bind_double(stmt, 3, record.scrollRatio)
            sqlite3_bind_int(stmt, 4, Int32(record.totalChapters))
            sqlite3_bind_text(stmt, 5, record.chapterTitle, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 6, record.updatedAt.timeIntervalSince1970)
            sqlite3_step(stmt)
        }
    }

    func deleteBookData(bookId: UUID) {
        queue.async { [weak self] in
            guard let db = self?.db else { return }
            for table in ["annotations", "bookmarks", "reading_progress"] {
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, "DELETE FROM \(table) WHERE book_id = ?;", -1, &stmt, nil) == SQLITE_OK {
                    sqlite3_bind_text(stmt, 1, bookId.uuidString, -1, SQLITE_TRANSIENT)
                    sqlite3_step(stmt)
                    sqlite3_finalize(stmt)
                }
            }
        }
    }

    // MARK: - Full JSON Export / Import for WebDAV Sync

    struct SyncSnapshot: Codable {
        var annotations: [ReaderAnnotation]
        var bookmarks: [ReaderBookmark]
        var progress: [BookReadingProgress]
        var exportedAt: Date
    }

    func exportAllAsJSON() -> Data? {
        let snap = SyncSnapshot(
            annotations: fetchAnnotations(),
            bookmarks: fetchBookmarks(),
            progress: fetchAllProgress(),
            exportedAt: Date()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        return try? encoder.encode(snap)
    }

    func importAllFromJSON(_ data: Data) -> Bool {
        guard let snap = try? JSONDecoder().decode(SyncSnapshot.self, from: data) else {
            return false
        }
        for ann in snap.annotations { upsertAnnotation(ann) }
        for bm in snap.bookmarks { insertBookmark(bm) }
        for prog in snap.progress { upsertProgress(prog) }
        return true
    }

    private func colText(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }
}

// MARK: - MainActor Store + Markdown Export + WebDAV Sync

@MainActor
final class AnnotationStore: ObservableObject {
    static let shared = AnnotationStore()

    @Published var annotationsByBook: [UUID: [ReaderAnnotation]] = [:]
    @Published var bookmarksByBook: [UUID: [ReaderBookmark]] = [:]

    @AppStorage("aura_webdav_url") var webdavURL: String = ""
    @AppStorage("aura_webdav_user") var webdavUser: String = ""
    @AppStorage("aura_webdav_pass") var webdavPass: String = ""

    private init() {}

    func loadForBook(_ bookId: UUID) {
        annotationsByBook[bookId] = ReaderDatabase.shared.fetchAnnotations(bookId: bookId)
        bookmarksByBook[bookId] = ReaderDatabase.shared.fetchBookmarks(bookId: bookId)
    }

    func annotations(for bookId: UUID) -> [ReaderAnnotation] {
        if let cached = annotationsByBook[bookId] { return cached }
        let fetched = ReaderDatabase.shared.fetchAnnotations(bookId: bookId)
        annotationsByBook[bookId] = fetched
        return fetched
    }

    func bookmarks(for bookId: UUID) -> [ReaderBookmark] {
        if let cached = bookmarksByBook[bookId] { return cached }
        let fetched = ReaderDatabase.shared.fetchBookmarks(bookId: bookId)
        bookmarksByBook[bookId] = fetched
        return fetched
    }

    func addAnnotation(_ item: ReaderAnnotation) {
        var list = annotationsByBook[item.bookId] ?? ReaderDatabase.shared.fetchAnnotations(bookId: item.bookId)
        list.removeAll { $0.id == item.id }
        list.insert(item, at: 0)
        annotationsByBook[item.bookId] = list
        ReaderDatabase.shared.upsertAnnotation(item)
    }

    func deleteAnnotation(_ item: ReaderAnnotation) {
        annotationsByBook[item.bookId]?.removeAll { $0.id == item.id }
        ReaderDatabase.shared.deleteAnnotation(id: item.id)
    }

    func isChapterBookmarked(bookId: UUID, chapterIndex: Int) -> ReaderBookmark? {
        bookmarks(for: bookId).first { $0.chapterIndex == chapterIndex }
    }

    func toggleBookmark(bookId: UUID, chapterIndex: Int, scrollRatio: Double, chapterTitle: String, excerpt: String = "") -> Bool {
        if let existing = isChapterBookmarked(bookId: bookId, chapterIndex: chapterIndex) {
            bookmarksByBook[bookId]?.removeAll { $0.id == existing.id }
            ReaderDatabase.shared.deleteBookmark(id: existing.id)
            return false
        } else {
            let item = ReaderBookmark(
                bookId: bookId,
                chapterIndex: chapterIndex,
                scrollRatio: scrollRatio,
                chapterTitle: chapterTitle,
                excerpt: excerpt
            )
            var list = bookmarksByBook[bookId] ?? ReaderDatabase.shared.fetchBookmarks(bookId: bookId)
            list.insert(item, at: 0)
            bookmarksByBook[bookId] = list
            ReaderDatabase.shared.insertBookmark(item)
            return true
        }
    }

    func deleteBookmark(_ item: ReaderBookmark) {
        bookmarksByBook[item.bookId]?.removeAll { $0.id == item.id }
        ReaderDatabase.shared.deleteBookmark(id: item.id)
    }

    // MARK: - Markdown Export

    func exportMarkdown(for book: DownloadedBook) -> String {
        let anns = annotations(for: book.id)
        let bms = bookmarks(for: book.id)
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short

        var md = "# 《\(book.title)》读书笔记\n\n"
        md += "- 作者：\(book.author)\n"
        md += "- 导出时间：\(df.string(from: Date()))\n\n"

        if !anns.isEmpty {
            md += "## 划线与批注（\(anns.count)）\n\n"
            for ann in anns {
                md += "### \(ann.chapterTitle)\n\n"
                md += "> \(ann.quote)\n\n"
                if !ann.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    md += "**笔记**：\(ann.note)\n\n"
                }
                md += "*\(df.string(from: ann.createdAt))*\n\n---\n\n"
            }
        }

        if !bms.isEmpty {
            md += "## 书签（\(bms.count)）\n\n"
            for bm in bms {
                let pct = Int((bm.scrollRatio * 100).rounded())
                md += "- **\(bm.chapterTitle)**（\(pct)%） — *\(df.string(from: bm.createdAt))*\n"
            }
        }

        if anns.isEmpty && bms.isEmpty {
            md += "_暂无划线、批注或书签。_\n"
        }
        return md
    }

    // MARK: - WebDAV Incremental Sync

    private func buildSyncEndpointURL() -> URL? {
        let trimmed = webdavURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let base = URL(string: trimmed) else { return nil }
        if base.lastPathComponent.hasSuffix(".json") {
            return base
        }
        return base.appendingPathComponent("aurabooks_sync.json")
    }

    private func applyBasicAuth(to request: inout URLRequest) {
        if !webdavUser.isEmpty || !webdavPass.isEmpty {
            let token = Data("\(webdavUser):\(webdavPass)".utf8).base64EncodedString()
            request.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        }
    }

    func syncWebDAVUpload() async -> String {
        guard let targetURL = buildSyncEndpointURL() else {
            return "请先填写有效的 WebDAV 地址（例如 https://dav.example.com/dav/）"
        }
        guard let payload = ReaderDatabase.shared.exportAllAsJSON() else {
            return "生成本地同步数据失败"
        }

        var req = URLRequest(url: targetURL)
        req.httpMethod = "PUT"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = payload
        applyBasicAuth(to: &req)

        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return "无效服务器响应" }
            if (200...299).contains(http.statusCode) {
                return "WebDAV 上传同步成功（\(ByteCountFormatter.string(fromByteCount: Int64(payload.count), countStyle: .file))）"
            }
            return "WebDAV 上传返回状态码 \(http.statusCode)，请检查账号权限或目录是否存在"
        } catch {
            return "WebDAV 上传失败：\(error.localizedDescription)"
        }
    }

    func syncWebDAVDownload() async -> String {
        guard let targetURL = buildSyncEndpointURL() else {
            return "请先填写有效的 WebDAV 地址"
        }

        var req = URLRequest(url: targetURL)
        req.httpMethod = "GET"
        req.timeoutInterval = 20
        applyBasicAuth(to: &req)

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return "无效服务器响应" }
            guard (200...299).contains(http.statusCode) else {
                return "WebDAV 下载返回状态码 \(http.statusCode)"
            }
            if ReaderDatabase.shared.importAllFromJSON(data) {
                annotationsByBook.removeAll()
                bookmarksByBook.removeAll()
                ReadingProgressStore.shared.reloadFromDatabase()
                return "已从 WebDAV 恢复笔记、书签与阅读进度"
            }
            return "云端同步文件格式不匹配"
        } catch {
            return "WebDAV 下载失败：\(error.localizedDescription)"
        }
    }
}
