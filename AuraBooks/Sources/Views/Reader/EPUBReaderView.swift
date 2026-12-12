import SwiftUI
import WebKit

struct EPUBReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = ReaderSettingsStore.shared

    let book: DownloadedBook

    @State private var package: EPUBBookPackage?
    @State private var loadError: String?
    @State private var currentChapterIndex: Int = 0
    @State private var currentScrollRatio: Double = 0
    @State private var pendingScrollRatio: Double?
    @State private var pendingFragment: String?

    @State private var showChrome: Bool = true
    @State private var showTOC: Bool = false
    @State private var showTypography: Bool = false
    @State private var showShare: Bool = false

    private var theme: ReaderTheme {
        settings.currentTheme
    }

    private var currentChapterTitle: String {
        guard let package, package.chapters.indices.contains(currentChapterIndex) else {
            return book.title
        }
        return package.chapters[currentChapterIndex].title
    }

    private var overallPercentText: String {
        guard let package, !package.chapters.isEmpty else { return "" }
        let total = max(package.chapters.count, 1)
        let exact = (Double(currentChapterIndex) + currentScrollRatio) / Double(total)
        let pct = min(max(Int((exact * 100.0).rounded()), 1), 100)
        return "第 \(currentChapterIndex + 1) / \(total) 章 · \(pct)%"
    }

    var body: some View {
        ZStack {
            theme.backgroundColor
                .ignoresSafeArea()

            if let package, package.chapters.indices.contains(currentChapterIndex) {
                EPUBWebViewRepresentable(
                    package: package,
                    chapterIndex: currentChapterIndex,
                    theme: theme,
                    fontSize: settings.fontSize,
                    lineHeight: settings.lineHeight,
                    useSerif: settings.useSerif,
                    pendingScrollRatio: $pendingScrollRatio,
                    pendingFragment: $pendingFragment,
                    onTapToggleChrome: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showChrome.toggle()
                        }
                        HapticEngine.shared.play(.softTick)
                    },
                    onScrollRatioChange: { ratio in
                        currentScrollRatio = ratio
                        saveCurrentProgress(package: package, ratio: ratio)
                    },
                    onNavigateChapter: { targetIndex, fragment in
                        jumpToChapter(targetIndex, fragment: fragment, scrollRatio: 0)
                    }
                )
                .ignoresSafeArea(edges: .bottom)
            } else if let loadError {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(theme.accentColor)
                    Text(loadError)
                        .font(.system(size: 14, design: .rounded))
                        .foregroundStyle(theme.textColor.opacity(0.8))
                        .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button("关闭") { dismiss() }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .liquidGlassCapsule(tintOpacity: 0.08)
                        Button("外部应用打开") { showShare = true }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(theme.accentColor, in: Capsule())
                            .foregroundStyle(.black)
                    }
                }
                .padding(24)
            } else {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(theme.accentColor)
                        .scaleEffect(1.15)
                    Text("正在解析《\(book.title)》...")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textColor.opacity(0.75))
                }
            }

            if showChrome {
                VStack {
                    ReaderTopGlassBar(
                        title: book.title,
                        subtitle: currentChapterTitle,
                        isDark: theme.isDark,
                        accent: theme.accentColor,
                        showTOCButton: package != nil,
                        showTypographyButton: true,
                        onClose: { dismiss() },
                        onTOC: { showTOC = true },
                        onTypography: { showTypography = true },
                        onShare: { showShare = true }
                    )
                    .padding(.horizontal, 14)
                    .padding(.top, 8)

                    Spacer()

                    if let package, !package.chapters.isEmpty {
                        bottomChapterBar(package: package)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .task {
            await loadEPUB()
        }
        .sheet(isPresented: $showTOC) {
            if let package {
                EPUBTOCSheet(
                    package: package,
                    currentChapterIndex: currentChapterIndex
                ) { entry in
                    jumpToChapter(entry.chapterIndex, fragment: entry.fragment, scrollRatio: 0)
                    showTOC = false
                }
            }
        }
        .sheet(isPresented: $showTypography) {
            ReaderTypographySheet()
        }
        .sheet(isPresented: $showShare) {
            ActivityShareSheet(items: [book.fileURL])
        }
    }

    private func bottomChapterBar(package: EPUBBookPackage) -> some View {
        let fg: Color = theme.isDark ? .white : Color(red: 0.12, green: 0.14, blue: 0.18)
        let hasPrev = currentChapterIndex > 0
        let hasNext = currentChapterIndex + 1 < package.chapters.count

        return HStack(spacing: 12) {
            Button {
                HapticEngine.shared.play(.pillSwitch)
                jumpToChapter(currentChapterIndex - 1, fragment: nil, scrollRatio: 0)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("上一章")
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(hasPrev ? fg : fg.opacity(0.3))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .disabled(!hasPrev)
            .buttonStyle(LiquidGlassButtonStyle(scale: 0.94))

            Spacer()

            Text(overallPercentText)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(fg.opacity(0.78))
                .lineLimit(1)

            Spacer()

            Button {
                HapticEngine.shared.play(.pillSwitch)
                jumpToChapter(currentChapterIndex + 1, fragment: nil, scrollRatio: 0)
            } label: {
                HStack(spacing: 4) {
                    Text("下一章")
                    Image(systemName: "chevron.right")
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(hasNext ? theme.accentColor : fg.opacity(0.3))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .disabled(!hasNext)
            .buttonStyle(LiquidGlassButtonStyle(scale: 0.94))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .liquidGlassCapsule(
            tint: theme.isDark ? .white : .black,
            tintOpacity: theme.isDark ? 0.09 : 0.04,
            borderOpacity: theme.isDark ? 0.36 : 0.18
        )
    }

    private func loadEPUB() async {
        let fileURL = book.fileURL
        let bookId = book.id
        let fallbackTitle = book.title

        do {
            let parsed = try await Task.detached(priority: .userInitiated) {
                let rootDir = try EPUBArchiveExtractor.extractIfNeeded(epubURL: fileURL, bookId: bookId)
                return try EPUBPackageParser.parse(rootDirectory: rootDir, fallbackTitle: fallbackTitle)
            }.value

            self.package = parsed
            if let saved = ReadingProgressStore.shared.progress(for: book.id),
               parsed.chapters.indices.contains(saved.chapterIndex) {
                self.currentChapterIndex = saved.chapterIndex
                self.currentScrollRatio = saved.scrollRatio
                self.pendingScrollRatio = saved.scrollRatio
            } else {
                saveCurrentProgress(package: parsed, ratio: 0)
            }
        } catch {
            self.loadError = error.localizedDescription
            HapticEngine.shared.play(.errorPulse)
        }
    }

    private func jumpToChapter(_ index: Int, fragment: String?, scrollRatio: Double) {
        guard let package, package.chapters.indices.contains(index) else { return }
        currentChapterIndex = index
        currentScrollRatio = scrollRatio
        pendingFragment = fragment
        pendingScrollRatio = fragment == nil ? scrollRatio : nil
        saveCurrentProgress(package: package, ratio: scrollRatio)
    }

    private func saveCurrentProgress(package: EPUBBookPackage, ratio: Double) {
        guard package.chapters.indices.contains(currentChapterIndex) else { return }
        ReadingProgressStore.shared.updateProgress(
            bookId: book.id,
            chapterIndex: currentChapterIndex,
            scrollRatio: ratio,
            totalChapters: package.chapters.count,
            chapterTitle: package.chapters[currentChapterIndex].title
        )
    }
}

// MARK: - TOC Sheet

private struct EPUBTOCSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sourceStore: SourceStore

    let package: EPUBBookPackage
    let currentChapterIndex: Int
    let onSelect: (EPUBTOCEntry) -> Void

    private var accent: Color { sourceStore.currentTheme.primaryColor }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 14) {
                HStack {
                    Text("目录（\(package.toc.count)）")
                        .font(.system(size: 17, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("关闭") { dismiss() }
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                }
                .padding(.top, 18)
                .padding(.horizontal, 18)

                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 8) {
                        ForEach(package.toc) { entry in
                            let isCurrent = entry.chapterIndex == currentChapterIndex
                            Button {
                                HapticEngine.shared.play(.pillSwitch)
                                onSelect(entry)
                            } label: {
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(isCurrent ? accent : Color.white.opacity(0.22))
                                        .frame(width: 7, height: 7)
                                    Text(entry.title)
                                        .font(.system(size: 14, weight: isCurrent ? .bold : .medium, design: .serif))
                                        .foregroundStyle(isCurrent ? accent : .white.opacity(0.88))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    Text("第 \(entry.chapterIndex + 1) 章")
                                        .font(.system(size: 11, design: .rounded))
                                        .foregroundStyle(.white.opacity(0.42))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .liquidGlassCard(
                                    cornerRadius: 14,
                                    tint: isCurrent ? accent : .white,
                                    tintOpacity: isCurrent ? 0.14 : 0.04
                                )
                            }
                            .buttonStyle(LiquidGlassButtonStyle(scale: 0.98))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                }
            }
        }
    }
}

// MARK: - Weak WKScriptMessageHandler Proxy

private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - WKWebView EPUB Renderer

private struct EPUBWebViewRepresentable: UIViewRepresentable {
    let package: EPUBBookPackage
    let chapterIndex: Int
    let theme: ReaderTheme
    let fontSize: Double
    let lineHeight: Double
    let useSerif: Bool

    @Binding var pendingScrollRatio: Double?
    @Binding var pendingFragment: String?

    let onTapToggleChrome: () -> Void
    let onScrollRatioChange: (Double) -> Void
    let onNavigateChapter: (Int, String?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            package: package,
            onTapToggleChrome: onTapToggleChrome,
            onScrollRatioChange: onScrollRatioChange,
            onNavigateChapter: onNavigateChapter
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        let proxy = WeakScriptMessageProxy(context.coordinator)
        contentController.add(proxy, name: "auraReader")

        let config = WKWebViewConfiguration()
        config.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = theme.uiBackgroundColor
        webView.scrollView.backgroundColor = theme.uiBackgroundColor
        webView.navigationDelegate = context.coordinator

        context.coordinator.syncStyle(
            theme: theme,
            fontSize: fontSize,
            lineHeight: lineHeight,
            useSerif: useSerif
        )
        context.coordinator.pendingScroll = pendingScrollRatio
        context.coordinator.pendingFragment = pendingFragment
        context.coordinator.loadedChapterIndex = chapterIndex

        let chapterURL = package.chapters[chapterIndex].fileURL
        webView.loadFileURL(chapterURL, allowingReadAccessTo: package.rootDirectory)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let styleChanged = context.coordinator.syncStyle(
            theme: theme,
            fontSize: fontSize,
            lineHeight: lineHeight,
            useSerif: useSerif
        )

        if styleChanged {
            webView.backgroundColor = theme.uiBackgroundColor
            webView.scrollView.backgroundColor = theme.uiBackgroundColor
        }

        if context.coordinator.loadedChapterIndex != chapterIndex {
            context.coordinator.loadedChapterIndex = chapterIndex
            context.coordinator.pendingScroll = pendingScrollRatio
            context.coordinator.pendingFragment = pendingFragment
            DispatchQueue.main.async {
                self.pendingScrollRatio = nil
                self.pendingFragment = nil
            }
            let chapterURL = package.chapters[chapterIndex].fileURL
            webView.loadFileURL(chapterURL, allowingReadAccessTo: package.rootDirectory)
        } else if styleChanged {
            context.coordinator.applyStylingJS(to: webView)
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "auraReader")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let package: EPUBBookPackage
        var loadedChapterIndex: Int = -1
        var pendingScroll: Double?
        var pendingFragment: String?

        private var theme: ReaderTheme = .obsidian
        private var fontSize: Double = 18
        private var lineHeight: Double = 1.75
        private var useSerif: Bool = true

        private let onTapToggleChrome: () -> Void
        private let onScrollRatioChange: (Double) -> Void
        private let onNavigateChapter: (Int, String?) -> Void

        init(
            package: EPUBBookPackage,
            onTapToggleChrome: @escaping () -> Void,
            onScrollRatioChange: @escaping (Double) -> Void,
            onNavigateChapter: @escaping (Int, String?) -> Void
        ) {
            self.package = package
            self.onTapToggleChrome = onTapToggleChrome
            self.onScrollRatioChange = onScrollRatioChange
            self.onNavigateChapter = onNavigateChapter
        }

        @discardableResult
        func syncStyle(theme: ReaderTheme, fontSize: Double, lineHeight: Double, useSerif: Bool) -> Bool {
            let changed = self.theme != theme || self.fontSize != fontSize || self.lineHeight != lineHeight || self.useSerif != useSerif
            self.theme = theme
            self.fontSize = fontSize
            self.lineHeight = lineHeight
            self.useSerif = useSerif
            return changed
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            applyStylingJS(to: webView)
            installInteractionJS(to: webView)

            if let frag = pendingFragment, !frag.isEmpty {
                pendingFragment = nil
                let escaped = frag.replacingOccurrences(of: "'", with: "\\'")
                let js = "var el = document.getElementById('\(escaped)'); if (el) { el.scrollIntoView({behavior:'auto', block:'start'}); }"
                webView.evaluateJavaScript(js, completionHandler: nil)
            } else if let ratio = pendingScroll, ratio > 0.01 {
                pendingScroll = nil
                let js = "setTimeout(function(){ var h = document.documentElement.scrollHeight - window.innerHeight; if (h > 0) { window.scrollTo(0, h * \(ratio)); } }, 60);"
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated,
                  let targetURL = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            if targetURL.isFileURL {
                let targetPath = targetURL.standardizedFileURL.path
                if let idx = package.chapters.firstIndex(where: { $0.fileURL.standardizedFileURL.path == targetPath }) {
                    if idx != loadedChapterIndex {
                        let frag = targetURL.fragment
                        DispatchQueue.main.async {
                            self.onNavigateChapter(idx, frag)
                        }
                        decisionHandler(.cancel)
                        return
                    }
                }
                decisionHandler(.allow)
                return
            }

            if ["http", "https"].contains(targetURL.scheme?.lowercased() ?? "") {
                UIApplication.shared.open(targetURL)
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
        }

        func applyStylingJS(to webView: WKWebView) {
            let fontStack = useSerif
                ? "Georgia, 'Songti SC', 'STSong', 'Noto Serif CJK SC', serif"
                : "-apple-system, 'PingFang SC', 'Helvetica Neue', sans-serif"

            let css = """
            html, body {
              background-color: \(theme.backgroundHex) !important;
              color: \(theme.textHex) !important;
              font-family: \(fontStack) !important;
              font-size: \(Int(fontSize))px !important;
              line-height: \(lineHeight) !important;
              margin: 0 !important;
              padding: 68px 22px 88px 22px !important;
              max-width: 100vw !important;
              overflow-x: hidden !important;
              -webkit-text-size-adjust: 100%;
              word-wrap: break-word;
            }
            * {
              color: inherit !important;
              background-color: transparent !important;
              max-width: 100% !important;
              box-sizing: border-box !important;
            }
            a { color: \(theme.accentHex) !important; text-decoration: none !important; }
            img, svg, figure {
              max-width: 100% !important;
              height: auto !important;
              border-radius: 8px;
              display: block;
              margin: 14px auto !important;
            }
            h1, h2, h3, h4 {
              line-height: 1.38 !important;
              margin-top: 1.2em !important;
              margin-bottom: 0.6em !important;
            }
            p {
              margin-top: 0.65em !important;
              margin-bottom: 0.65em !important;
              text-align: justify;
            }
            """
            let escapedCSS = css
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "`", with: "\\`")
                .replacingOccurrences(of: "$", with: "\\$")

            let js = """
            (function() {
              var s = document.getElementById('aura-reader-style');
              if (!s) {
                s = document.createElement('style');
                s.id = 'aura-reader-style';
                document.head.appendChild(s);
              }
              s.textContent = `\(escapedCSS)`;
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        private func installInteractionJS(to webView: WKWebView) {
            let js = """
            (function() {
              if (window.__auraInstalled) return;
              window.__auraInstalled = true;
              var scrollTimer = null;
              window.addEventListener('scroll', function() {
                if (scrollTimer) clearTimeout(scrollTimer);
                scrollTimer = setTimeout(function() {
                  var maxH = document.documentElement.scrollHeight - window.innerHeight;
                  var ratio = maxH > 0 ? Math.min(Math.max(window.scrollY / maxH, 0), 1) : 0;
                  window.webkit.messageHandlers.auraReader.postMessage({ type: 'scroll', ratio: ratio });
                }, 220);
              }, { passive: true });

              document.addEventListener('click', function(e) {
                if (e.target && e.target.closest('a')) return;
                var sel = window.getSelection ? window.getSelection().toString() : '';
                if (sel && sel.length > 0) return;
                window.webkit.messageHandlers.auraReader.postMessage({ type: 'tap' });
              });
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            if type == "tap" {
                DispatchQueue.main.async {
                    self.onTapToggleChrome()
                }
            } else if type == "scroll", let ratio = body["ratio"] as? Double {
                DispatchQueue.main.async {
                    self.onScrollRatioChange(ratio)
                }
            }
        }
    }
}
