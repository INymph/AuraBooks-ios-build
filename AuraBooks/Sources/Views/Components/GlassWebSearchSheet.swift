import SwiftUI
import WebKit

struct GlassWebSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var downloadManager: DownloadManager

    let initialEngine: WebSearchEngineItem
    let query: String
    var overrideURL: URL? = nil

    @State private var selectedEngine: WebSearchEngineItem
    @State private var targetURL: URL?
    @State private var currentURL: URL?
    @State private var pageTitle: String = ""
    @State private var estimatedProgress: Double = 0
    @State private var isLoading: Bool = false
    @State private var canGoBack: Bool = false
    @State private var canGoForward: Bool = false
    @State private var webCommand: WebCommand?

    @State private var downloadProgress: Double?
    @State private var downloadingName: String = ""
    @State private var completedBook: DownloadedBook?
    @State private var readingBook: DownloadedBook?
    @State private var shareBook: DownloadedBook?

    enum WebCommand: Equatable {
        case back(UUID)
        case forward(UUID)
        case reload(UUID)
    }

    init(initialEngine: WebSearchEngineItem, query: String, overrideURL: URL? = nil) {
        self.initialEngine = initialEngine
        self.query = query
        self.overrideURL = overrideURL
        _selectedEngine = State(initialValue: initialEngine)
        _targetURL = State(initialValue: overrideURL ?? initialEngine.buildSearchURL(for: query))
    }

    private var accent: Color {
        sourceStore.currentTheme.primaryColor
    }

    private var canDirectSaveCurrentURL: Bool {
        guard let currentURL else { return false }
        return BookFormatKind.isEbookExtension(currentURL.pathExtension)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            LiquidAmbientBackground()

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 8)

                if overrideURL == nil && !sourceStore.enabledWebEngines.isEmpty {
                    engineSwitcherStrip
                        .padding(.bottom, 8)
                }

                // Thin refractive progress indicator
                GeometryReader { geo in
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [accent, sourceStore.currentTheme.secondaryColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: isLoading ? max(24, geo.size.width * estimatedProgress) : 0, height: 2)
                        .opacity(isLoading ? 1 : 0)
                        .animation(.easeOut(duration: 0.2), value: estimatedProgress)
                        .animation(.easeInOut(duration: 0.2), value: isLoading)
                }
                .frame(height: 2)

                ZStack {
                    if let url = targetURL {
                        GlassWebViewRepresentable(
                            urlToLoad: url,
                            engineName: selectedEngine.name,
                            command: webCommand,
                            onStateChange: { current, title, progress, loading, back, forward in
                                self.currentURL = current
                                self.pageTitle = title
                                self.estimatedProgress = progress
                                self.isLoading = loading
                                self.canGoBack = back
                                self.canGoForward = forward
                            },
                            onDownloadProgress: { name, ratio in
                                self.downloadingName = name
                                self.downloadProgress = ratio
                            },
                            onDownloadFinished: { book in
                                self.downloadProgress = nil
                                self.completedBook = book
                            },
                            onDownloadFailed: { msg in
                                self.downloadProgress = nil
                                downloadManager.showToast(msg)
                            }
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "link.badge.plus")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(.white.opacity(0.6))
                            Text("网页检索链接格式无效，请在「书源」中检查 URL 模板")
                                .font(.system(size: 14, design: .rounded))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }

            bottomStatusOverlay
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
        .fullScreenCover(item: $readingBook) { book in
            BookReaderContainerView(book: book)
        }
        .sheet(item: $shareBook) { book in
            ActivityShareSheet(items: [book.fileURL])
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: 34)
                    .liquidGlassCapsule(tintOpacity: 0.1)
            }
            .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.92))

            HStack(spacing: 4) {
                Button {
                    webCommand = .back(UUID())
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(canGoBack ? .white : .white.opacity(0.3))
                        .frame(width: 30, height: 34)
                }
                .disabled(!canGoBack)
                .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.92))

                Button {
                    webCommand = .forward(UUID())
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(canGoForward ? .white : .white.opacity(0.3))
                        .frame(width: 30, height: 34)
                }
                .disabled(!canGoForward)
                .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.92))
            }
            .padding(.horizontal, 4)
            .liquidGlassCapsule(tintOpacity: 0.07)

            VStack(alignment: .leading, spacing: 1) {
                Text(pageTitle.isEmpty ? selectedEngine.name : pageTitle)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(currentURL?.host ?? targetURL?.host ?? "")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)

            if canDirectSaveCurrentURL, let directURL = currentURL {
                Button {
                    let ext = BookFormatKind.detect(fromFilenameOrType: directURL.pathExtension)
                    let book = BookItem(
                        id: directURL.absoluteString,
                        title: directURL.deletingPathExtension().lastPathComponent,
                        author: selectedEngine.name,
                        summary: "",
                        coverURL: nil,
                        links: [BookDownloadLink(format: ext, url: directURL)],
                        sourceName: selectedEngine.name,
                        language: nil,
                        year: nil,
                        popularityNote: nil
                    )
                    if let link = book.links.first {
                        downloadManager.startDownload(book: book, link: link)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("存书架")
                    }
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule(tint: accent, tintOpacity: 0.16)
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .downloadStart, scale: 0.94))
            }

            Button {
                webCommand = .reload(UUID())
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(width: 34, height: 34)
                    .liquidGlassCapsule(tintOpacity: 0.08)
            }
            .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.92))

            if let safariURL = currentURL ?? targetURL {
                Button {
                    openURL(safariURL)
                } label: {
                    Image(systemName: "safari")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 34, height: 34)
                        .liquidGlassCapsule(tintOpacity: 0.08)
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.92))
            }
        }
    }

    private var engineSwitcherStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sourceStore.enabledWebEngines) { engine in
                    let isSelected = engine.id == selectedEngine.id
                    Button {
                        guard engine.id != selectedEngine.id else { return }
                        selectedEngine = engine
                        targetURL = engine.buildSearchURL(for: query)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: engine.iconSystemName)
                                .font(.system(size: 11, weight: .semibold))
                            Text(engine.name)
                                .font(.system(size: 12, weight: isSelected ? .bold : .medium, design: .rounded))
                        }
                        .foregroundStyle(isSelected ? accent : .white.opacity(0.76))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .liquidGlassCapsule(
                            tint: isSelected ? accent : .white,
                            tintOpacity: isSelected ? 0.16 : 0.05,
                            borderOpacity: isSelected ? 0.55 : 0.25
                        )
                    }
                    .buttonStyle(LiquidGlassButtonStyle(haptic: .pillSwitch, scale: 0.95))
                }
            }
            .padding(.horizontal, 14)
        }
    }

    @ViewBuilder
    private var bottomStatusOverlay: some View {
        if let ratio = downloadProgress {
            HStack(spacing: 12) {
                ProgressView(value: ratio)
                    .progressViewStyle(.linear)
                    .tint(accent)
                Text(downloadingName.isEmpty ? "正在下载电子书..." : downloadingName)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(Int(ratio * 100))%")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .liquidGlass(cornerRadius: 18, tint: accent, tintOpacity: 0.14)
        } else if let saved = completedBook {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("已拦截并存入书架")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                    Text(saved.fileName)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    readingBook = saved
                } label: {
                    Text("立即阅读")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(accent, in: Capsule())
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.95))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .liquidGlass(cornerRadius: 18, tint: accent, tintOpacity: 0.16)
        }
    }
}

// MARK: - WKWebView + WKDownloadDelegate Bridge

private struct GlassWebViewRepresentable: UIViewRepresentable {
    let urlToLoad: URL
    let engineName: String
    let command: GlassWebSearchSheet.WebCommand?
    let onStateChange: (URL?, String, Double, Bool, Bool, Bool) -> Void
    let onDownloadProgress: (String, Double) -> Void
    let onDownloadFinished: (DownloadedBook) -> Void
    let onDownloadFailed: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            engineName: engineName,
            onStateChange: onStateChange,
            onDownloadProgress: onDownloadProgress,
            onDownloadFinished: onDownloadFinished,
            onDownloadFailed: onDownloadFailed
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = UIColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1.0)
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        context.coordinator.observe(webView: webView)
        context.coordinator.lastLoadedURL = urlToLoad
        webView.load(URLRequest(url: urlToLoad))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.engineName = engineName

        if context.coordinator.lastLoadedURL != urlToLoad {
            context.coordinator.lastLoadedURL = urlToLoad
            webView.load(URLRequest(url: urlToLoad))
        }

        if let command, context.coordinator.lastCommand != command {
            context.coordinator.lastCommand = command
            switch command {
            case .back:
                if webView.canGoBack { webView.goBack() }
            case .forward:
                if webView.canGoForward { webView.goForward() }
            case .reload:
                webView.reload()
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        var engineName: String
        var lastLoadedURL: URL?
        var lastCommand: GlassWebSearchSheet.WebCommand?

        private let onStateChange: (URL?, String, Double, Bool, Bool, Bool) -> Void
        private let onDownloadProgress: (String, Double) -> Void
        private let onDownloadFinished: (DownloadedBook) -> Void
        private let onDownloadFailed: (String) -> Void

        private var observations: [NSKeyValueObservation] = []
        private var downloadDestinations: [ObjectIdentifier: (url: URL, name: String)] = [:]
        private var downloadProgressObservers: [ObjectIdentifier: NSKeyValueObservation] = [:]

        init(
            engineName: String,
            onStateChange: @escaping (URL?, String, Double, Bool, Bool, Bool) -> Void,
            onDownloadProgress: @escaping (String, Double) -> Void,
            onDownloadFinished: @escaping (DownloadedBook) -> Void,
            onDownloadFailed: @escaping (String) -> Void
        ) {
            self.engineName = engineName
            self.onStateChange = onStateChange
            self.onDownloadProgress = onDownloadProgress
            self.onDownloadFinished = onDownloadFinished
            self.onDownloadFailed = onDownloadFailed
        }

        func observe(webView: WKWebView) {
            let pushState: (WKWebView) -> Void = { [weak self] wv in
                DispatchQueue.main.async {
                    self?.onStateChange(
                        wv.url,
                        wv.title ?? "",
                        wv.estimatedProgress,
                        wv.isLoading,
                        wv.canGoBack,
                        wv.canGoForward
                    )
                }
            }

            observations = [
                webView.observe(\.url, options: .new) { wv, _ in pushState(wv) },
                webView.observe(\.title, options: .new) { wv, _ in pushState(wv) },
                webView.observe(\.estimatedProgress, options: .new) { wv, _ in pushState(wv) },
                webView.observe(\.isLoading, options: .new) { wv, _ in pushState(wv) },
                webView.observe(\.canGoBack, options: .new) { wv, _ in pushState(wv) },
                webView.observe(\.canGoForward, options: .new) { wv, _ in pushState(wv) }
            ]
        }

        // Open target="_blank" inside same WKWebView
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }

        // Intercept downloadable ebook files
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            let response = navigationResponse.response
            let mime = (response.mimeType ?? "").lowercased()
            let ext = (response.suggestedFilename as NSString?)?.pathExtension.lowercased()
                ?? response.url?.pathExtension.lowercased()
                ?? ""

            let httpHeaders = (response as? HTTPURLResponse)?.allHeaderFields
            let disposition = (httpHeaders?["Content-Disposition"] as? String ?? "").lowercased()
            let isAttachment = disposition.contains("attachment")

            let ebookMimes = [
                "application/epub+zip",
                "application/x-mobipocket-ebook",
                "application/x-fictionbook+xml",
                "application/x-cbz"
            ]

            let shouldDownload = !navigationResponse.canShowMIMEType
                || ebookMimes.contains(mime)
                || (isAttachment && BookFormatKind.isEbookExtension(ext))
                || (mime == "application/octet-stream" && BookFormatKind.isEbookExtension(ext))
                || (["epub", "mobi", "azw3", "fb2", "cbz"].contains(ext))

            if shouldDownload {
                decisionHandler(.download)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(
            _ webView: WKWebView,
            navigationResponse: WKNavigationResponse,
            didBecome download: WKDownload
        ) {
            download.delegate = self
            let oid = ObjectIdentifier(download)
            let name = navigationResponse.response.suggestedFilename ?? "ebook"
            Task { @MainActor in
                HapticEngine.shared.play(.downloadStart)
                self.onDownloadProgress(name, 0.05)
            }

            let obs = download.progress.observe(\.fractionCompleted, options: .new) { [weak self] prog, _ in
                Task { @MainActor in
                    self?.onDownloadProgress(name, min(max(prog.fractionCompleted, 0.05), 0.99))
                }
            }
            downloadProgressObservers[oid] = obs
        }

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping (URL?) -> Void
        ) {
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "_" + suggestedFilename)
            let oid = ObjectIdentifier(download)
            downloadDestinations[oid] = (tempURL, suggestedFilename)
            completionHandler(tempURL)
        }

        func downloadDidFinish(_ download: WKDownload) {
            let oid = ObjectIdentifier(download)
            downloadProgressObservers.removeValue(forKey: oid)
            guard let info = downloadDestinations.removeValue(forKey: oid) else { return }
            let sourceLabel = engineName

            Task { @MainActor in
                if let saved = DownloadManager.shared.importExternalFile(
                    from: info.url,
                    suggestedFilename: info.name,
                    sourceName: sourceLabel,
                    moveInsteadOfCopy: true
                ) {
                    self.onDownloadFinished(saved)
                } else {
                    self.onDownloadFailed("网页文件保存失败")
                }
            }
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            let oid = ObjectIdentifier(download)
            downloadProgressObservers.removeValue(forKey: oid)
            downloadDestinations.removeValue(forKey: oid)
            Task { @MainActor in
                HapticEngine.shared.play(.errorPulse)
                self.onDownloadFailed("下载中断：\(error.localizedDescription)")
            }
        }
    }
}
