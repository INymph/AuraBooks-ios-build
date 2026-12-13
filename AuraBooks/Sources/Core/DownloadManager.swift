import Foundation
import SwiftUI

@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    @Published var shelf: [DownloadedBook] = []
    @Published var activeTasks: [String: Double] = [:]
    @Published var latestToastMessage: String?

    private var activeMeta: [String: (book: BookItem, link: BookDownloadLink)] = [:]
    private let delegateProxy = DownloadSessionDelegate()
    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config, delegate: delegateProxy, delegateQueue: nil)
    }()

    nonisolated static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    nonisolated static var bookshelfDirectory: URL {
        documentsDirectory.appendingPathComponent("Bookshelf", isDirectory: true)
    }

    private nonisolated static var indexFileURL: URL {
        documentsDirectory.appendingPathComponent("bookshelf_index.json")
    }

    private init() {
        ensureDirectories()
        loadShelf()
        setupDelegateCallbacks()
    }

    private nonisolated func ensureDirectories() {
        try? FileManager.default.createDirectory(
            at: Self.bookshelfDirectory,
            withIntermediateDirectories: true
        )
    }

    private func loadShelf() {
        guard let data = try? Data(contentsOf: Self.indexFileURL),
              let decoded = try? JSONDecoder().decode([DownloadedBook].self, from: data) else {
            shelf = []
            return
        }
        shelf = decoded.filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
    }

    private func saveShelf() {
        let snapshot = shelf
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: Self.indexFileURL, options: .atomic)
            }
        }
    }

    private func setupDelegateCallbacks() {
        delegateProxy.onProgress = { [weak self] key, progress in
            Task { @MainActor in
                self?.activeTasks[key] = progress
            }
        }

        delegateProxy.onFinished = { [weak self] key, tempLocation, suggestedName in
            Task { @MainActor in
                self?.handleDownloadFinished(key: key, tempLocation: tempLocation, suggestedName: suggestedName)
            }
        }

        delegateProxy.onError = { [weak self] key, error in
            Task { @MainActor in
                guard let self else { return }
                self.activeTasks.removeValue(forKey: key)
                self.activeMeta.removeValue(forKey: key)
                HapticEngine.shared.play(.errorPulse)
                self.showToast("下载失败：\(error?.localizedDescription ?? "请检查网络或尝试网页搜索下载")")
            }
        }
    }

    func progress(for url: URL) -> Double? {
        activeTasks[url.absoluteString]
    }

    func isDownloaded(bookTitle: String, format: BookFormatKind? = nil) -> DownloadedBook? {
        shelf.first { item in
            let titleMatch = item.title.caseInsensitiveCompare(bookTitle) == .orderedSame
            if let format {
                return titleMatch && item.formatKind == format
            }
            return titleMatch
        }
    }

    func startDownload(book: BookItem, link: BookDownloadLink) {
        let key = link.url.absoluteString
        guard activeTasks[key] == nil else { return }

        ensureDirectories()
        activeTasks[key] = 0.02
        activeMeta[key] = (book, link)
        HapticEngine.shared.play(.downloadStart)

        let task = urlSession.downloadTask(with: link.url)
        task.taskDescription = key
        task.resume()
    }

    // MARK: - Direct Wikisource Full-Text TXT Extraction

    func downloadWikisourceText(title: String, author: String) {
        let key = "wikisource://\(title)"
        guard activeTasks[key] == nil else { return }

        activeTasks[key] = 0.25
        HapticEngine.shared.play(.downloadStart)

        Task {
            let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? title
            guard let url = URL(
                string: "https://zh.wikisource.org/w/api.php?action=query&prop=extracts&explaintext=1&titles=\(encoded)&format=json"
            ) else {
                activeTasks.removeValue(forKey: key)
                HapticEngine.shared.play(.errorPulse)
                showToast("维基文库标题解析失败")
                return
            }

            do {
                var req = URLRequest(url: url)
                req.timeoutInterval = 20
                req.setValue("AuraBooks/1.2 (iOS Ebook Reader)", forHTTPHeaderField: "User-Agent")
                let (data, _) = try await URLSession.shared.data(for: req)

                struct ExtractResp: Decodable {
                    struct Query: Decodable {
                        struct Page: Decodable {
                            let title: String?
                            let extract: String?
                        }
                        let pages: [String: Page]
                    }
                    let query: Query?
                }

                let decoded = try JSONDecoder().decode(ExtractResp.self, from: data)
                let extract = decoded.query?.pages.values.first?.extract?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                guard !extract.isEmpty else {
                    activeTasks.removeValue(forKey: key)
                    HapticEngine.shared.play(.errorPulse)
                    showToast("该条目正文为空（可能为目录页，建议打开维基原页浏览章节）")
                    return
                }

                let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
                let headerText = "\(title)\n来源：中文维基文库\n\n\(extract)"
                try Data(headerText.utf8).write(to: tempFile, options: .atomic)

                activeTasks.removeValue(forKey: key)
                importExternalFile(
                    from: tempFile,
                    suggestedFilename: "\(title).txt",
                    title: title,
                    author: author,
                    sourceName: "维基文库",
                    moveInsteadOfCopy: true
                )
            } catch {
                activeTasks.removeValue(forKey: key)
                HapticEngine.shared.play(.errorPulse)
                showToast("提取维基文库正文失败：\(error.localizedDescription)")
            }
        }
    }

    private func handleDownloadFinished(key: String, tempLocation: URL, suggestedName: String?) {
        let meta = activeMeta.removeValue(forKey: key)
        activeTasks.removeValue(forKey: key)

        let fallbackTitle = meta?.book.title ?? suggestedName ?? "未命名电子书"
        let ext = meta?.link.format.rawValue ?? URL(string: key)?.pathExtension ?? "epub"
        let safeExt = BookFormatKind.isEbookExtension(ext) ? ext : "epub"
        let preferredName = "\(Self.sanitizeFilename(fallbackTitle)).\(safeExt)"

        if importExternalFile(
            from: tempLocation,
            suggestedFilename: preferredName,
            title: meta?.book.title,
            author: meta?.book.author,
            sourceName: meta?.book.sourceName ?? "直链下载",
            coverURLString: meta?.book.coverURL?.absoluteString,
            moveInsteadOfCopy: true
        ) == nil {
            HapticEngine.shared.play(.errorPulse)
            showToast("保存文件失败，请重试")
        }
    }

    // MARK: - Non-Blocking Local & Coordinated File Import

    func importExternalFileAsync(
        from sourceURL: URL,
        suggestedFilename: String? = nil,
        title: String? = nil,
        author: String? = nil,
        sourceName: String = "本地文件导入"
    ) async -> DownloadedBook? {
        let rawName = suggestedFilename ?? sourceURL.lastPathComponent
        let urlExt = URL(fileURLWithPath: rawName).pathExtension
        let sourceExt = sourceURL.pathExtension
        let finalExt = !urlExt.isEmpty ? urlExt : (!sourceExt.isEmpty ? sourceExt : "epub")

        let baseTitle: String = {
            if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return title
            }
            let stem = URL(fileURLWithPath: rawName).deletingPathExtension().lastPathComponent
            return stem.isEmpty ? "电子书" : stem
        }()

        let result: Result<(fileName: String, size: Int64), Error> = await Task.detached(priority: .userInitiated) {
            Self.copyFileSafelyOffMain(from: sourceURL, stem: Self.sanitizeFilename(baseTitle), ext: finalExt)
        }.value

        switch result {
        case .success(let info):
            let book = DownloadedBook(
                id: UUID(),
                title: baseTitle,
                author: author?.isEmpty == false ? author! : "本地导入",
                format: finalExt.uppercased(),
                fileName: info.fileName,
                fileSizeBytes: info.size,
                addedAt: Date(),
                sourceName: sourceName,
                coverURLString: nil
            )
            shelf.insert(book, at: 0)
            saveShelf()
            HapticEngine.shared.play(.downloadComplete)
            showToast("已导入书架：《\(book.title)》")
            return book
        case .failure(let err):
            HapticEngine.shared.play(.errorPulse)
            showToast("导入失败：\(err.localizedDescription)")
            return nil
        }
    }

    @discardableResult
    func importExternalFile(
        from sourceURL: URL,
        suggestedFilename: String? = nil,
        title: String? = nil,
        author: String? = nil,
        sourceName: String = "本地 / 网页导入",
        coverURLString: String? = nil,
        moveInsteadOfCopy: Bool = false
    ) -> DownloadedBook? {
        ensureDirectories()

        let rawName = suggestedFilename ?? sourceURL.lastPathComponent
        let urlExt = URL(fileURLWithPath: rawName).pathExtension
        let sourceExt = sourceURL.pathExtension
        let finalExt = !urlExt.isEmpty ? urlExt : (!sourceExt.isEmpty ? sourceExt : "epub")

        let baseTitle: String = {
            if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return title
            }
            let stem = URL(fileURLWithPath: rawName).deletingPathExtension().lastPathComponent
            return stem.isEmpty ? "电子书" : stem
        }()

        let fileName = Self.uniqueFileName(stem: Self.sanitizeFilename(baseTitle), ext: finalExt)
        let destURL = Self.bookshelfDirectory.appendingPathComponent(fileName)

        do {
            let needsScopedAccess = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if needsScopedAccess {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
            }

            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            if moveInsteadOfCopy {
                try FileManager.default.moveItem(at: sourceURL, to: destURL)
            } else {
                try FileManager.default.copyItem(at: sourceURL, to: destURL)
            }

            let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

            let book = DownloadedBook(
                id: UUID(),
                title: baseTitle,
                author: author?.isEmpty == false ? author! : "未知作者",
                format: finalExt.uppercased(),
                fileName: fileName,
                fileSizeBytes: size,
                addedAt: Date(),
                sourceName: sourceName,
                coverURLString: coverURLString
            )

            shelf.insert(book, at: 0)
            saveShelf()
            HapticEngine.shared.play(.downloadComplete)
            showToast("已入库：《\(book.title)》")
            return book
        } catch {
            HapticEngine.shared.play(.errorPulse)
            showToast("保存失败：\(error.localizedDescription)")
            return nil
        }
    }

    private nonisolated static func copyFileSafelyOffMain(from sourceURL: URL, stem: String, ext: String) -> Result<(fileName: String, size: Int64), Error> {
        try? FileManager.default.createDirectory(at: bookshelfDirectory, withIntermediateDirectories: true)

        let needsScopedAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if needsScopedAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let fileName = uniqueFileName(stem: stem, ext: ext)
        let destURL = bookshelfDirectory.appendingPathComponent(fileName)

        var coordinatorError: NSError?
        var copyError: Error?

        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: sourceURL, options: .withoutChanges, error: &coordinatorError) { actualURL in
            do {
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.copyItem(at: actualURL, to: destURL)
            } catch {
                copyError = error
            }
        }

        if let err = copyError ?? coordinatorError {
            return .failure(err)
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return .success((fileName, size))
    }

    func updateTags(for bookId: UUID, tags: [String]) {
        guard let idx = shelf.firstIndex(where: { $0.id == bookId }) else { return }
        let cleaned = Array(Set(tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
        shelf[idx].tags = cleaned
        saveShelf()
    }

    func removeBook(_ book: DownloadedBook) {
        try? FileManager.default.removeItem(at: book.fileURL)
        shelf.removeAll { $0.id == book.id }
        saveShelf()
        HapticEngine.shared.play(.softTick)
    }

    func showToast(_ message: String) {
        latestToastMessage = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            if self.latestToastMessage == message {
                self.latestToastMessage = nil
            }
        }
    }

    private nonisolated static func sanitizeFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        let cleaned = raw.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = String(cleaned.prefix(72))
        return clipped.isEmpty ? "Book" : clipped
    }

    private nonisolated static func uniqueFileName(stem: String, ext: String) -> String {
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        var candidate = "\(stem).\(cleanExt)"
        var counter = 2
        while FileManager.default.fileExists(atPath: bookshelfDirectory.appendingPathComponent(candidate).path) {
            candidate = "\(stem)_\(counter).\(cleanExt)"
            counter += 1
        }
        return candidate
    }
}

// MARK: - URLSessionDownloadDelegate Helper

private final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate {
    var onProgress: ((String, Double) -> Void)?
    var onFinished: ((String, URL, String?) -> Void)?
    var onError: ((String, Error?) -> Void)?

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let key = downloadTask.taskDescription else { return }
        if totalBytesExpectedToWrite > 0 {
            let ratio = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            onProgress?(key, min(max(ratio, 0.02), 0.99))
        } else {
            onProgress?(key, 0.35)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let key = downloadTask.taskDescription else { return }

        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            let err = NSError(domain: "AuraBooksDownload", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "服务器返回状态码 \(http.statusCode)"
            ])
            onError?(key, err)
            return
        }

        let tempCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_" + (downloadTask.response?.suggestedFilename ?? "ebook"))
        do {
            try FileManager.default.copyItem(at: location, to: tempCopy)
            onFinished?(key, tempCopy, downloadTask.response?.suggestedFilename)
        } catch {
            onError?(key, error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let key = task.taskDescription else { return }
        onError?(key, error)
    }
}
