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

    private func ensureDirectories() {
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
        if let data = try? JSONEncoder().encode(shelf) {
            try? data.write(to: Self.indexFileURL, options: .atomic)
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

    func startDownload(book: BookItem, link: BookDownloadLink, httpHeaders: [String: String] = [:]) {
        let key = link.url.absoluteString
        guard activeTasks[key] == nil else { return }

        ensureDirectories()
        activeTasks[key] = 0.02
        activeMeta[key] = (book, link)
        HapticEngine.shared.play(.downloadStart)

        let task: URLSessionDownloadTask
        if httpHeaders.isEmpty {
            task = urlSession.downloadTask(with: link.url)
        } else {
            var request = URLRequest(url: link.url)
            for (name, value) in httpHeaders { request.setValue(value, forHTTPHeaderField: name) }
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                             forHTTPHeaderField: "User-Agent")
            task = urlSession.downloadTask(with: request)
        }
        task.taskDescription = key
        task.resume()
    }

    private func handleDownloadFinished(key: String, tempLocation: URL, suggestedName: String?) {
        let meta = activeMeta.removeValue(forKey: key)
        activeTasks.removeValue(forKey: key)

        let fallbackTitle = meta?.book.title ?? suggestedName ?? "未命名电子书"
        let ext = meta?.link.format.rawValue ?? URL(string: key)?.pathExtension ?? "epub"
        let safeExt = BookFormatKind.isEbookExtension(ext) ? ext : "epub"
        let preferredName = "\(sanitizeFilename(fallbackTitle)).\(safeExt)"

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

        let fileName = uniqueFileName(stem: sanitizeFilename(baseTitle), ext: finalExt)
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
            return nil
        }
    }

    /// 从系统文件选择器导入：自己持有安全作用域 + NSFileCoordinator（iCloud 占位文件也能取到）
    @discardableResult
    func importPicked(urls: [URL]) -> (imported: Int, failures: [String]) {
        ensureDirectories()
        var ok = 0
        var failures: [String] = []

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            guard FileManager.default.isReadableFile(atPath: url.path) else {
                // iCloud / 其它 App 的文件：先协调下载到本地
                let temp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("import-\(UUID().uuidString)-")
                    .appendingPathExtension(url.pathExtension)
                var coordError: NSError?
                var copyError: Error?
                NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordError) { readable in
                    do { try FileManager.default.copyItem(at: readable, to: temp) } catch { copyError = error }
                }
                if let copyError {
                    failures.append("\(url.lastPathComponent)：\(copyError.localizedDescription)")
                    continue
                }
                if coordError != nil, !FileManager.default.fileExists(atPath: temp.path) {
                    failures.append("\(url.lastPathComponent)：读取失败")
                    continue
                }
                if importExternalFile(from: temp, sourceName: "本地文件导入", moveInsteadOfCopy: true) != nil {
                    ok += 1
                } else {
                    failures.append("\(url.lastPathComponent)：入库失败")
                }
                continue
            }

            if importExternalFile(from: url, sourceName: "本地文件导入") != nil {
                ok += 1
            } else {
                failures.append("\(url.lastPathComponent)：入库失败")
            }
        }

        if ok > 0 {
            showToast(ok == 1 ? "已导入 1 本电子书" : "已导入 \(ok) 本电子书")
        }
        if let first = failures.first {
            showToast("导入失败：\(first)")
        }
        return (ok, failures)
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

    private func sanitizeFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        let cleaned = raw.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = String(cleaned.prefix(72))
        return clipped.isEmpty ? "Book" : clipped
    }

    private func uniqueFileName(stem: String, ext: String) -> String {
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        var candidate = "\(stem).\(cleanExt)"
        var counter = 2
        while FileManager.default.fileExists(atPath: Self.bookshelfDirectory.appendingPathComponent(candidate).path) {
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

        // Copy out of system temporary URL synchronously before delegate returns!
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
