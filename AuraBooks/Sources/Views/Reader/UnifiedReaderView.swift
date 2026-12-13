import SwiftUI

private enum LoadedBookEngine {
    case epub(EPUBBookPackage)
    case textChapters([TextChapterItem])

    var chapterCount: Int {
        switch self {
        case .epub(let pkg): return pkg.chapters.count
        case .textChapters(let chaps): return chaps.count
        }
    }

    func chapterTitle(at index: Int) -> String {
        switch self {
        case .epub(let pkg):
            return pkg.chapters.indices.contains(index) ? pkg.chapters[index].title : ""
        case .textChapters(let chaps):
            return chaps.indices.contains(index) ? chaps[index].title : ""
        }
    }

    func drawerChapters() -> [ReaderDrawerChapter] {
        switch self {
        case .epub(let pkg):
            return pkg.toc.map { ReaderDrawerChapter(id: $0.chapterIndex, title: $0.title, fragment: $0.fragment) }
        case .textChapters(let chaps):
            return chaps.map { ReaderDrawerChapter(id: $0.id, title: $0.title, fragment: nil) }
        }
    }

    func contentSource(at index: Int) -> BookContentSource? {
        switch self {
        case .epub(let pkg):
            guard pkg.chapters.indices.contains(index) else { return nil }
            return .epubFile(fileURL: pkg.chapters[index].fileURL, rootDir: pkg.rootDirectory)
        case .textChapters(let chaps):
            guard chaps.indices.contains(index) else { return nil }
            let html = TextBookParser.buildHTMLDocument(chapter: chaps[index])
            return .htmlString(html: html, chapterToken: "txt_\(index)_\(chaps[index].title.hashValue)")
        }
    }
}

struct UnifiedReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = ReaderSettingsStore.shared
    @ObservedObject private var annotationStore = AnnotationStore.shared
    @ObservedObject private var tts = TTSManager.shared

    let book: DownloadedBook
    let format: BookFormatKind

    @State private var engine: LoadedBookEngine?
    @State private var loadError: String?
    @State private var currentChapterIndex: Int = 0
    @State private var currentPage: Int = 0
    @State private var totalPages: Int = 1
    @State private var currentScrollRatio: Double = 0

    @State private var pendingScrollRatio: Double?
    @State private var pendingFragment: String?
    @State private var pendingKeyword: String?
    @State private var webCommand: WebReaderCommand?

    @State private var extractedChapterPlainText: String = ""
    @State private var selectedText: String = ""
    @State private var editingAnnotation: ReaderAnnotation?
    @State private var dictionaryTerm: String?
    @State private var aiPromptOverride: String?
    @State private var aiContextOverride: String?

    @State private var showChrome: Bool = false
    @State private var showInitialHint: Bool = true
    @State private var showDrawer: Bool = false
    @State private var showTypography: Bool = false
    @State private var showSearch: Bool = false
    @State private var showTTSPanel: Bool = false
    @State private var showAICompanion: Bool = false
    @State private var showShare: Bool = false

    private var accent: Color { settings.effectiveAccentColor }
    private var isDark: Bool { settings.effectiveIsDark }

    private var currentChapterTitle: String {
        engine?.chapterTitle(at: currentChapterIndex) ?? book.title
    }

    private var currentChapterAnnotations: [ReaderAnnotation] {
        annotationStore.annotations(for: book.id).filter { $0.chapterIndex == currentChapterIndex }
    }

    private var isCurrentBookmarked: Bool {
        annotationStore.isChapterBookmarked(bookId: book.id, chapterIndex: currentChapterIndex) != nil
    }

    private var overallPercentText: String {
        let total = max(engine?.chapterCount ?? 1, 1)
        let exact = (Double(currentChapterIndex) + currentScrollRatio) / Double(total)
        let pct = min(max(Int((exact * 100.0).rounded()), 1), 100)
        if settings.readingMode == .paged {
            return "第\(currentChapterIndex + 1)/\(total)章 · \(currentPage + 1)/\(max(totalPages, 1))页 · \(pct)%"
        }
        return "第\(currentChapterIndex + 1)/\(total)章 · \(pct)%"
    }

    var body: some View {
        ZStack {
            settings.effectiveBackgroundColor
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.25), value: settings.themeRaw)

            if let engine, let source = engine.contentSource(at: currentChapterIndex) {
                UnifiedBookWebView(
                    source: source,
                    chapterIndex: currentChapterIndex,
                    settingsSignature: settings.styleSignature,
                    annotations: currentChapterAnnotations,
                    command: webCommand,
                    initialScrollRatio: pendingScrollRatio,
                    initialFragment: pendingFragment,
                    initialHighlightKeyword: pendingKeyword,
                    onTapCenterChrome: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showChrome.toggle()
                        }
                        HapticEngine.shared.play(.softTick)
                    },
                    onPageOrScrollUpdate: { page, total, ratio in
                        currentPage = page
                        totalPages = total
                        currentScrollRatio = ratio
                        pendingScrollRatio = nil
                        pendingFragment = nil
                        pendingKeyword = nil
                        saveProgress(ratio: ratio)
                    },
                    onRequestChapterDelta: { delta in
                        let target = currentChapterIndex + delta
                        if engine.chapterCount > 0 && target >= 0 && target < engine.chapterCount {
                            jumpToChapter(target, ratio: delta < 0 ? 0.98 : 0.0, fragment: nil, keyword: nil)
                            HapticEngine.shared.play(.pillSwitch)
                        } else {
                            HapticEngine.shared.play(.softTick)
                        }
                    },
                    onNavigateEPUBFile: { fileURL, fragment in
                        if case .epub(let pkg) = engine,
                           let idx = pkg.chapters.firstIndex(where: { $0.fileURL.standardizedFileURL.path == fileURL.standardizedFileURL.path }) {
                            jumpToChapter(idx, ratio: 0, fragment: fragment, keyword: nil)
                        }
                    },
                    onSelectionChanged: { text in
                        selectedText = text
                    },
                    onPlainTextExtracted: { text in
                        extractedChapterPlainText = text
                        if tts.isSpeaking && !tts.isPaused {
                            startTTSOnCurrentChapter(text: text)
                        }
                    },
                    onTapExistingAnnotation: { annId in
                        if let found = currentChapterAnnotations.first(where: { $0.id == annId }) {
                            editingAnnotation = found
                            HapticEngine.shared.play(.softTick)
                        }
                    }
                )
                .ignoresSafeArea(edges: .bottom)
            } else if let loadError {
                errorFallbackView(loadError)
            } else {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(accent)
                        .scaleEffect(1.15)
                    Text("正在极速排版《\(book.title)》...")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(settings.effectiveTextColor.opacity(0.75))
                }
            }

            // Subtle first-open gesture hint (auto-dismisses in 2.2s)
            if showInitialHint && engine != nil && !showChrome {
                VStack {
                    Spacer()
                    Text("轻触中央呼出菜单 · 左右点击或滑动翻页")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule(tintOpacity: 0.14)
                        .padding(.bottom, 26)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // Text Selection Floating Toolbar
            if !selectedText.isEmpty {
                VStack {
                    Spacer()
                    selectionToolbar
                        .padding(.horizontal, 14)
                        .padding(.bottom, showChrome ? 124 : 24)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Active TTS Mini Floating Bar
            if tts.isSpeaking && selectedText.isEmpty && !showChrome {
                VStack {
                    Spacer()
                    ttsMiniBar
                        .padding(.horizontal, 18)
                        .padding(.bottom, 16)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Minimalist Liquid Glass Chrome
            if showChrome, let engine {
                VStack {
                    topChromeBar
                        .padding(.horizontal, 14)
                        .padding(.top, 8)

                    Spacer()

                    bottomChromeBar(engine: engine)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(isDark ? .dark : .light)
        .task {
            annotationStore.loadForBook(book.id)
            await loadBook()
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation(.easeOut(duration: 0.35)) {
                showInitialHint = false
            }
        }
        .onDisappear {
            tts.stop()
        }
        .sheet(isPresented: $showDrawer) {
            if let engine {
                ReaderNotesAndBookmarksSheet(
                    book: book,
                    chapters: engine.drawerChapters(),
                    currentChapterIndex: currentChapterIndex,
                    onSelectChapter: { idx, frag in
                        jumpToChapter(idx, ratio: 0, fragment: frag, keyword: nil)
                    },
                    onSelectBookmark: { bm in
                        jumpToChapter(bm.chapterIndex, ratio: bm.scrollRatio, fragment: nil, keyword: nil)
                    },
                    onSelectAnnotation: { ann in
                        jumpToChapter(ann.chapterIndex, ratio: 0, fragment: nil, keyword: ann.quote)
                    }
                )
            }
        }
        .sheet(isPresented: $showTypography) {
            ReaderTypographyPanel()
        }
        .sheet(isPresented: $showSearch) {
            ReaderSearchSheet(
                bookTitle: book.title,
                runSearch: { query in
                    await performFullSearch(query: query)
                },
                onSelectHit: { hit in
                    jumpToChapter(hit.chapterIndex, ratio: 0, fragment: nil, keyword: hit.keyword)
                }
            )
        }
        .sheet(isPresented: $showTTSPanel) {
            TTSControlPanel {
                startTTSOnCurrentChapter(text: extractedChapterPlainText)
            }
        }
        .sheet(isPresented: $showAICompanion) {
            AICompanionSheet(
                bookTitle: book.title,
                chapterTitle: currentChapterTitle,
                contextText: aiContextOverride ?? extractedChapterPlainText,
                initialPrompt: aiPromptOverride
            )
        }
        .sheet(item: $editingAnnotation) { ann in
            NoteEditorSheet(quote: ann.quote, noteText: ann.note) { newNote in
                var updated = ann
                updated.note = newNote
                annotationStore.addAnnotation(updated)
            }
        }
        .sheet(isPresented: Binding(
            get: { dictionaryTerm != nil },
            set: { if !$0 { dictionaryTerm = nil } }
        )) {
            if let dictionaryTerm {
                DictionaryLookupSheet(term: dictionaryTerm)
            }
        }
        .sheet(isPresented: $showShare) {
            ActivityShareSheet(items: [book.fileURL])
        }
    }

    // MARK: - Top & Bottom Chrome

    private var topChromeBar: some View {
        let fg: Color = isDark ? .white : Color(red: 0.12, green: 0.14, blue: 0.18)

        return HStack(spacing: 8) {
            Button {
                HapticEngine.shared.play(.glassTap)
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(fg)
                    .frame(width: 34, height: 34)
                    .background(fg.opacity(0.08), in: Circle())
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(book.title)
                    .font(.system(size: 13, weight: .semibold, design: .serif))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                Text(currentChapterTitle)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(fg.opacity(0.6))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                let added = annotationStore.toggleBookmark(
                    bookId: book.id,
                    chapterIndex: currentChapterIndex,
                    scrollRatio: currentScrollRatio,
                    chapterTitle: currentChapterTitle,
                    excerpt: String(extractedChapterPlainText.prefix(60))
                )
                HapticEngine.shared.play(added ? .downloadComplete : .softTick)
            } label: {
                Image(systemName: isCurrentBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isCurrentBookmarked ? accent : fg)
                    .frame(width: 32, height: 32)
            }

            Button {
                HapticEngine.shared.play(.glassTap)
                showSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(fg)
                    .frame(width: 32, height: 32)
            }

            Button {
                HapticEngine.shared.play(.glassTap)
                showShare = true
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(fg)
                    .frame(width: 32, height: 32)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .liquidGlassCapsule(
            tint: isDark ? .white : .black,
            tintOpacity: isDark ? 0.09 : 0.04,
            borderOpacity: isDark ? 0.36 : 0.18
        )
    }

    private func bottomChromeBar(engine: LoadedBookEngine) -> some View {
        let fg: Color = isDark ? .white : Color(red: 0.12, green: 0.14, blue: 0.18)
        let hasPrev = currentChapterIndex > 0
        let hasNext = currentChapterIndex + 1 < engine.chapterCount

        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    HapticEngine.shared.play(.pillSwitch)
                    jumpToChapter(currentChapterIndex - 1, ratio: 0, fragment: nil, keyword: nil)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(hasPrev ? fg : fg.opacity(0.3))
                        .frame(width: 32, height: 30)
                }
                .disabled(!hasPrev)

                Spacer()

                Text(overallPercentText)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(fg.opacity(0.8))

                Spacer()

                Button {
                    HapticEngine.shared.play(.pillSwitch)
                    jumpToChapter(currentChapterIndex + 1, ratio: 0, fragment: nil, keyword: nil)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(hasNext ? accent : fg.opacity(0.3))
                        .frame(width: 32, height: 30)
                }
                .disabled(!hasNext)
            }

            HStack(spacing: 0) {
                chromeToolButton(icon: "list.bullet", label: "目录笔记", fg: fg) {
                    showDrawer = true
                }
                chromeToolButton(icon: "textformat.size", label: "排版主题", fg: fg) {
                    showTypography = true
                }
                chromeToolButton(icon: tts.isSpeaking ? "headphones.circle.fill" : "headphones", label: "听书", fg: tts.isSpeaking ? accent : fg) {
                    if !tts.isSpeaking {
                        startTTSOnCurrentChapter(text: extractedChapterPlainText)
                    }
                    showTTSPanel = true
                }
                chromeToolButton(icon: "sparkles", label: "AI 伴读", fg: accent) {
                    aiContextOverride = nil
                    aiPromptOverride = nil
                    showAICompanion = true
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlass(
            cornerRadius: 24,
            tint: isDark ? .white : .black,
            tintOpacity: isDark ? 0.09 : 0.04,
            borderOpacity: isDark ? 0.36 : 0.18
        )
    }

    private func chromeToolButton(icon: String, label: String, fg: Color, action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.play(.glassTap)
            action()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
    }

    // MARK: - Selection Floating Bar

    private var selectionToolbar: some View {
        let colors = ["#FDE047", "#86EFAC", "#7DD3FC", "#FDA4AF"]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(colors, id: \.self) { hex in
                    Button {
                        let ann = ReaderAnnotation(
                            bookId: book.id,
                            chapterIndex: currentChapterIndex,
                            chapterTitle: currentChapterTitle,
                            quote: selectedText,
                            colorHex: hex,
                            style: "highlight"
                        )
                        annotationStore.addAnnotation(ann)
                        HapticEngine.shared.play(.downloadComplete)
                        webCommand = WebReaderCommand(kind: .clearSelection)
                    } label: {
                        Circle()
                            .fill(Color(hexString: hex) ?? .yellow)
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1))
                    }
                }

                Divider().frame(height: 18).overlay(Color.white.opacity(0.25))

                Button {
                    let ann = ReaderAnnotation(
                        bookId: book.id,
                        chapterIndex: currentChapterIndex,
                        chapterTitle: currentChapterTitle,
                        quote: selectedText,
                        colorHex: "#6EE7F9",
                        style: "underline"
                    )
                    annotationStore.addAnnotation(ann)
                    HapticEngine.shared.play(.glassTap)
                    webCommand = WebReaderCommand(kind: .clearSelection)
                } label: {
                    Image(systemName: "underline")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Button {
                    let ann = ReaderAnnotation(
                        bookId: book.id,
                        chapterIndex: currentChapterIndex,
                        chapterTitle: currentChapterTitle,
                        quote: selectedText,
                        colorHex: "#FDE047",
                        style: "highlight"
                    )
                    editingAnnotation = ann
                    webCommand = WebReaderCommand(kind: .clearSelection)
                } label: {
                    Image(systemName: "note.text.badge.plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Button {
                    UIPasteboard.general.string = selectedText
                    HapticEngine.shared.play(.softTick)
                    webCommand = WebReaderCommand(kind: .clearSelection)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Button {
                    dictionaryTerm = selectedText
                    HapticEngine.shared.play(.glassTap)
                } label: {
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Button {
                    aiContextOverride = selectedText
                    aiPromptOverride = "请结合原文语境解析这段选文：\n「\(selectedText)」"
                    showAICompanion = true
                    webCommand = WebReaderCommand(kind: .clearSelection)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                        Text("AI解读")
                    }
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(accent, in: Capsule())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .liquidGlassCapsule(tint: .black, tintOpacity: 0.55, borderOpacity: 0.4)
    }

    // MARK: - TTS Floating Mini Bar

    private var ttsMiniBar: some View {
        HStack(spacing: 10) {
            Button {
                showTTSPanel = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .foregroundStyle(accent)
                    Text(tts.currentSentence.isEmpty ? "正在听书..." : tts.currentSentence)
                        .font(.system(size: 12, weight: .medium, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                tts.pauseOrResume()
            } label: {
                Image(systemName: tts.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 30, height: 30)
            }

            Button {
                tts.stop()
                webCommand = WebReaderCommand(kind: .highlightTTS(""))
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 28, height: 28)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .liquidGlassCapsule(tint: .black, tintOpacity: 0.5, borderOpacity: 0.35)
    }

    private func errorFallbackView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(accent)
            Text(message)
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(settings.effectiveTextColor.opacity(0.85))
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("关闭") { dismiss() }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .liquidGlassCapsule(tintOpacity: 0.08)
                Button("外部应用打开") { showShare = true }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(accent, in: Capsule())
                    .foregroundStyle(.black)
            }
        }
        .padding(24)
    }

    // MARK: - Loading, Jumping, Search & TTS Hooks

    private func loadBook() async {
        let fileURL = book.fileURL
        let bookId = book.id
        let title = book.title
        let fmt = format

        do {
            let loaded: LoadedBookEngine = try await Task.detached(priority: .userInitiated) {
                switch fmt {
                case .epub:
                    let rootDir = try EPUBArchiveExtractor.extractIfNeeded(epubURL: fileURL, bookId: bookId)
                    let pkg = try EPUBPackageParser.parse(rootDirectory: rootDir, fallbackTitle: title)
                    return .epub(pkg)
                case .mobi:
                    guard let extracted = MOBITextExtractor.extractPlainText(from: fileURL) else {
                        throw NSError(domain: "AuraBooksMOBI", code: -1, userInfo: [
                            NSLocalizedDescriptionKey: "该 MOBI 文件可能受 DRM 保护或采用加密格式，暂不支持内置解析，请使用外部阅读器打开。"
                        ])
                    }
                    let chaps = TextBookParser.parseRawText(extracted, bookTitle: title)
                    return .textChapters(chaps)
                default:
                    let chaps = TextBookParser.parse(fileURL: fileURL, bookTitle: title, isFB2: fmt == .fb2)
                    if chaps.isEmpty {
                        throw NSError(domain: "AuraBooksTXT", code: -1, userInfo: [
                            NSLocalizedDescriptionKey: "无法读取或解码该文档内容。"
                        ])
                    }
                    return .textChapters(chaps)
                }
            }.value

            self.engine = loaded
            if let saved = ReadingProgressStore.shared.progress(for: book.id),
               saved.chapterIndex >= 0 && saved.chapterIndex < loaded.chapterCount {
                self.currentChapterIndex = saved.chapterIndex
                self.currentScrollRatio = saved.scrollRatio
                self.pendingScrollRatio = saved.scrollRatio
            } else {
                saveProgress(ratio: 0)
            }
        } catch {
            self.loadError = error.localizedDescription
            HapticEngine.shared.play(.errorPulse)
        }
    }

    private func jumpToChapter(_ index: Int, ratio: Double, fragment: String?, keyword: String?) {
        guard let engine, index >= 0 && index < engine.chapterCount else { return }
        currentChapterIndex = index
        currentScrollRatio = ratio
        pendingFragment = fragment
        pendingKeyword = keyword
        pendingScrollRatio = (fragment == nil && keyword == nil) ? ratio : nil
        selectedText = ""
        saveProgress(ratio: ratio)
    }

    private func saveProgress(ratio: Double) {
        guard let engine else { return }
        ReadingProgressStore.shared.updateProgress(
            bookId: book.id,
            chapterIndex: currentChapterIndex,
            scrollRatio: ratio,
            totalChapters: max(engine.chapterCount, 1),
            chapterTitle: engine.chapterTitle(at: currentChapterIndex)
        )
    }

    private func performFullSearch(query: String) async -> [BookSearchHit] {
        guard let engine else { return [] }
        return await Task.detached(priority: .userInitiated) {
            switch engine {
            case .epub(let pkg):
                return TextBookParser.searchEPUBPackage(pkg, query: query)
            case .textChapters(let chaps):
                return TextBookParser.searchTextChapters(chaps, query: query)
            }
        }.value
    }

    private func startTTSOnCurrentChapter(text: String) {
        let sourceText: String
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sourceText = text
        } else if case .textChapters(let chaps) = engine, chaps.indices.contains(currentChapterIndex) {
            sourceText = chaps[currentChapterIndex].bodyText
        } else {
            return
        }

        tts.startSpeaking(
            chapterText: sourceText,
            onSentenceChange: { sentence in
                webCommand = WebReaderCommand(kind: .highlightTTS(sentence))
            },
            onChapterFinished: {
                guard let engine else {
                    tts.stop()
                    return
                }
                if currentChapterIndex + 1 < engine.chapterCount {
                    jumpToChapter(currentChapterIndex + 1, ratio: 0, fragment: nil, keyword: nil)
                } else {
                    tts.stop()
                }
            }
        )
    }
}
