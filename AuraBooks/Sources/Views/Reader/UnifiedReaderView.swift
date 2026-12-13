import SwiftUI

private enum NativeBookSource {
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

    nonisolated func loadBlocks(at index: Int) -> [ChapterContentBlock] {
        switch self {
        case .epub(let pkg):
            guard pkg.chapters.indices.contains(index) else { return [] }
            return EPUBBlockParser.parseBlocks(from: pkg.chapters[index].fileURL)
        case .textChapters(let chaps):
            guard chaps.indices.contains(index) else { return [] }
            return EPUBBlockParser.parseBlocks(from: chaps[index])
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

    @State private var source: NativeBookSource?
    @State private var loadError: String?

    @State private var blocksCache: [Int: [ChapterContentBlock]] = [:]
    @State private var pagesCache: [Int: [PaginatedPage]] = [:]
    @State private var activeConfig: ReaderLayoutConfig?
    @State private var viewportSize: CGSize = .zero

    @State private var currentChapterIndex: Int = 0
    @State private var currentPageIndex: Int = 0
    @State private var currentCharOffset: Int = 0
    @State private var pageScrubber: Double = 1

    @State private var jumpCommand: NativePageJumpCommand?
    @State private var turnCommand: NativeTurnDeltaCommand?
    @State private var clearSelectionCommand: NativeClearSelectionCommand?

    @State private var selectedText: String = ""
    @State private var flashKeyword: String?
    @State private var editingAnnotation: ReaderAnnotation?
    @State private var dictionaryTerm: String?
    @State private var aiPromptOverride: String?
    @State private var aiContextOverride: String?

    @State private var showChrome: Bool = false
    @State private var showTypographyDrawer: Bool = false
    @State private var showInitialHint: Bool = true
    @State private var showDrawer: Bool = false
    @State private var showSearch: Bool = false
    @State private var showTTSPanel: Bool = false
    @State private var showAICompanion: Bool = false
    @State private var showShare: Bool = false

    private var accent: Color { settings.effectiveAccentColor }
    private var isDark: Bool { settings.effectiveIsDark }

    private var currentChapterTitle: String {
        source?.chapterTitle(at: currentChapterIndex) ?? book.title
    }

    private var currentChapterPages: [PaginatedPage] {
        pagesCache[currentChapterIndex] ?? []
    }

    private var currentPageModel: PaginatedPage? {
        let pages = currentChapterPages
        guard !pages.isEmpty else { return nil }
        let safeIdx = min(max(currentPageIndex, 0), pages.count - 1)
        return pages[safeIdx]
    }

    private var currentChapterPlainText: String {
        if let blocks = blocksCache[currentChapterIndex] {
            return EPUBBlockParser.plainText(from: blocks)
        }
        return ""
    }

    private var isCurrentBookmarked: Bool {
        annotationStore.isChapterBookmarked(bookId: book.id, chapterIndex: currentChapterIndex) != nil
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                settings.effectiveBackgroundColor
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.2), value: settings.themeRaw)

                if let source, let activeConfig {
                    if settings.pageTurnStyle == .verticalScroll {
                        NativeScrollBookView(
                            chapterIndex: currentChapterIndex,
                            totalChapters: source.chapterCount,
                            chapterTitle: currentChapterTitle,
                            blocks: blocksCache[currentChapterIndex] ?? [],
                            ttsSentence: tts.isSpeaking ? tts.currentSentence : "",
                            onTapCenterChrome: {
                                toggleChrome()
                            },
                            onRequestChapterDelta: { delta in
                                let target = currentChapterIndex + delta
                                if target >= 0 && target < source.chapterCount {
                                    Task { await switchToChapter(target, targetPage: 0, keyword: nil) }
                                }
                            }
                        )
                    } else if let currentPageModel {
                        NativePagedBookView(
                            style: settings.pageTurnStyle,
                            currentPage: currentPageModel,
                            chapterTitle: currentChapterTitle,
                            config: activeConfig,
                            annotationsForChapter: { chIdx in
                                annotationStore.annotations(for: book.id).filter { $0.chapterIndex == chIdx }
                            },
                            titleForChapter: { chIdx in
                                source.chapterTitle(at: chIdx)
                            },
                            ttsSentence: tts.isSpeaking ? tts.currentSentence : "",
                            flashKeyword: flashKeyword,
                            jumpCommand: jumpCommand,
                            turnCommand: turnCommand,
                            clearSelectionCommand: clearSelectionCommand,
                            requestAdjacentPage: { page, delta in
                                adjacentPage(from: page, delta: delta)
                            },
                            requestSpecificPage: { chIdx, pgIdx in
                                specificPage(chapterIndex: chIdx, pageIndex: pgIdx)
                            },
                            onPageDidBecomeActive: { newPage in
                                handlePageActivated(newPage)
                            },
                            onTapCenterChrome: {
                                toggleChrome()
                            },
                            onSelectionChanged: { text in
                                selectedText = text
                            },
                            onTapExistingAnnotation: { ann in
                                editingAnnotation = ann
                                HapticEngine.shared.play(.softTick)
                            }
                        )
                        .id(settings.pageTurnStyleRaw)
                        .ignoresSafeArea()
                    } else {
                        loadingOverlay("正在计算分页...")
                    }
                } else if let loadError {
                    errorFallbackView(loadError)
                } else {
                    loadingOverlay("正在极速排版《\(book.title)》...")
                }

                // Initial subtle gesture hint (auto-hides in 2.2s)
                if showInitialHint && source != nil && !showChrome && !showTypographyDrawer {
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
                            .padding(.bottom, showChrome ? 132 : 24)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Active TTS Mini Bar
                if tts.isSpeaking && selectedText.isEmpty && !showChrome && !showTypographyDrawer {
                    VStack {
                        Spacer()
                        ttsMiniBar
                            .padding(.horizontal, 18)
                            .padding(.bottom, 16)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Apple Books Minimalist Floating HUD
                if showChrome && !showTypographyDrawer, let source {
                    VStack {
                        topChromeBar
                            .padding(.horizontal, 14)
                            .padding(.top, 8)

                        Spacer()

                        bottomAppleBooksDock(source: source)
                            .padding(.horizontal, 14)
                            .padding(.bottom, 12)
                    }
                    .transition(.opacity)
                }

                // Live-Preview Floating Aa Drawer
                if showTypographyDrawer {
                    ReaderTypographyOverlay {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showTypographyDrawer = false
                        }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(15)
                }
            }
            .onAppear {
                viewportSize = geo.size
            }
            .onChange(of: geo.size) { newSize in
                if newSize.width > 50 && newSize.height > 50 && newSize != viewportSize {
                    viewportSize = newSize
                    Task { await repaginateKeepingOffset() }
                }
            }
        }
        .preferredColorScheme(isDark ? .dark : .light)
        .onChange(of: settings.styleSignature) { _ in
            Task { await repaginateKeepingOffset() }
        }
        .task {
            annotationStore.loadForBook(book.id)
            await loadBookInitial(size: viewportSize)
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation(.easeOut(duration: 0.3)) {
                showInitialHint = false
            }
        }
        .onDisappear {
            tts.stop()
        }
        .sheet(isPresented: $showDrawer) {
            if let source {
                ReaderNotesAndBookmarksSheet(
                    book: book,
                    chapters: source.drawerChapters(),
                    currentChapterIndex: currentChapterIndex,
                    onSelectChapter: { idx, _ in
                        Task { await switchToChapter(idx, targetPage: 0, keyword: nil) }
                    },
                    onSelectBookmark: { bm in
                        Task {
                            await switchToChapter(bm.chapterIndex, targetRatio: bm.scrollRatio)
                        }
                    },
                    onSelectAnnotation: { ann in
                        Task { await switchToChapter(ann.chapterIndex, targetPage: 0, keyword: ann.quote) }
                    }
                )
            }
        }
        .sheet(isPresented: $showSearch) {
            ReaderSearchSheet(
                bookTitle: book.title,
                runSearch: { query in
                    await performFullSearch(query: query)
                },
                onSelectHit: { hit in
                    Task { await switchToChapter(hit.chapterIndex, targetPage: 0, keyword: hit.keyword) }
                }
            )
        }
        .sheet(isPresented: $showTTSPanel) {
            TTSControlPanel {
                startTTSOnCurrentPage()
            }
        }
        .sheet(isPresented: $showAICompanion) {
            AICompanionSheet(
                bookTitle: book.title,
                chapterTitle: currentChapterTitle,
                contextText: aiContextOverride ?? (currentPageModel?.plainText.isEmpty == false ? (currentPageModel?.plainText ?? "") : currentChapterPlainText),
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

    // MARK: - Top & Bottom Apple Books HUD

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
                let ratio = pageRatio(pageIndex: currentPageIndex, total: currentChapterPages.count)
                let added = annotationStore.toggleBookmark(
                    bookId: book.id,
                    chapterIndex: currentChapterIndex,
                    scrollRatio: ratio,
                    chapterTitle: currentChapterTitle,
                    excerpt: String((currentPageModel?.plainText ?? currentChapterPlainText).prefix(60))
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

    private func bottomAppleBooksDock(source: NativeBookSource) -> some View {
        let fg: Color = isDark ? .white : Color(red: 0.12, green: 0.14, blue: 0.18)
        let totalInChapter = max(currentChapterPages.count, 1)
        let hasPrevChap = currentChapterIndex > 0
        let hasNextChap = currentChapterIndex + 1 < source.chapterCount

        return VStack(spacing: 10) {
            if settings.pageTurnStyle != .verticalScroll && totalInChapter > 1 {
                HStack(spacing: 10) {
                    Text("\(Int(pageScrubber))")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                        .frame(width: 28, alignment: .trailing)

                    Slider(
                        value: $pageScrubber,
                        in: 1...Double(totalInChapter),
                        step: 1
                    ) { editing in
                        if !editing {
                            let targetIdx = min(max(Int(pageScrubber) - 1, 0), totalInChapter - 1)
                            currentPageIndex = targetIdx
                            jumpCommand = NativePageJumpCommand(chapterIndex: currentChapterIndex, pageIndex: targetIdx, animated: false)
                            if let pg = currentChapterPages[safe: targetIdx] {
                                currentCharOffset = pg.charOffsetInChapter
                            }
                            saveProgress()
                            HapticEngine.shared.play(.pillSwitch)
                        }
                    }
                    .tint(accent)

                    Text("\(totalInChapter)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(fg.opacity(0.6))
                        .frame(width: 28, alignment: .leading)
                }
            }

            HStack(spacing: 8) {
                Button {
                    HapticEngine.shared.play(.pillSwitch)
                    Task { await switchToChapter(currentChapterIndex - 1, targetPage: 0, keyword: nil) }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(hasPrevChap ? fg : fg.opacity(0.3))
                        .frame(width: 28, height: 28)
                }
                .disabled(!hasPrevChap)

                Text("第 \(currentChapterIndex + 1)/\(max(source.chapterCount, 1)) 章")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(fg.opacity(0.76))

                Button {
                    HapticEngine.shared.play(.pillSwitch)
                    Task { await switchToChapter(currentChapterIndex + 1, targetPage: 0, keyword: nil) }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(hasNextChap ? accent : fg.opacity(0.3))
                        .frame(width: 28, height: 28)
                }
                .disabled(!hasNextChap)

                Spacer()

                dockIconButton(icon: "list.bullet", label: "目录", fg: fg) {
                    showDrawer = true
                }
                dockIconButton(icon: "textformat.size", label: "Aa", fg: fg) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        showChrome = false
                        showTypographyDrawer = true
                    }
                }
                dockIconButton(icon: tts.isSpeaking ? "headphones.circle.fill" : "headphones", label: "听书", fg: tts.isSpeaking ? accent : fg) {
                    if !tts.isSpeaking { startTTSOnCurrentPage() }
                    showTTSPanel = true
                }
                dockIconButton(icon: "sparkles", label: "AI", fg: accent) {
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

    private func dockIconButton(icon: String, label: String, fg: Color, action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.play(.glassTap)
            action()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(fg)
            .frame(width: 44, height: 34)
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
                        clearSelectionCommand = NativeClearSelectionCommand()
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
                    clearSelectionCommand = NativeClearSelectionCommand()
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
                    clearSelectionCommand = NativeClearSelectionCommand()
                } label: {
                    Image(systemName: "note.text.badge.plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Button {
                    UIPasteboard.general.string = selectedText
                    HapticEngine.shared.play(.softTick)
                    clearSelectionCommand = NativeClearSelectionCommand()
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
                    clearSelectionCommand = NativeClearSelectionCommand()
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

    private func loadingOverlay(_ label: String) -> some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(accent)
                .scaleEffect(1.15)
            Text(label)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(settings.effectiveTextColor.opacity(0.75))
        }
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

    // MARK: - Pagination, Chapter Preloading & Sync

    private func toggleChrome() {
        withAnimation(.easeOut(duration: 0.2)) {
            showChrome.toggle()
        }
        HapticEngine.shared.play(.softTick)
    }

    private func loadBookInitial(size: CGSize) async {
        let effectiveSize = (size.width > 50 && size.height > 50) ? size : UIScreen.main.bounds.size
        let fileURL = book.fileURL
        let bookId = book.id
        let title = book.title
        let fmt = format

        do {
            let loadedSource: NativeBookSource = try await Task.detached(priority: .userInitiated) {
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
                    return .textChapters(TextBookParser.parseRawText(extracted, bookTitle: title))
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

            self.source = loadedSource
            let cfg = ReaderLayoutConfig.from(settings: settings, pageSize: effectiveSize)
            self.activeConfig = cfg

            let saved = ReadingProgressStore.shared.progress(for: book.id)
            let startChapter = (saved != nil && saved!.chapterIndex >= 0 && saved!.chapterIndex < loadedSource.chapterCount)
                ? saved!.chapterIndex
                : 0
            let startRatio = saved?.scrollRatio ?? 0

            await ensureChapterPaginated(chapterIndex: startChapter, source: loadedSource, config: cfg)
            let pgs = pagesCache[startChapter] ?? []
            let startPageIdx = min(max(Int((startRatio * Double(max(pgs.count - 1, 0))).rounded()), 0), max(pgs.count - 1, 0))

            self.currentChapterIndex = startChapter
            self.currentPageIndex = startPageIdx
            self.pageScrubber = Double(startPageIdx + 1)
            self.currentCharOffset = pgs[safe: startPageIdx]?.charOffsetInChapter ?? 0
            self.jumpCommand = NativePageJumpCommand(chapterIndex: startChapter, pageIndex: startPageIdx, animated: false)

            prefetchAdjacentChapters(around: startChapter, source: loadedSource, config: cfg)
        } catch {
            self.loadError = error.localizedDescription
            HapticEngine.shared.play(.errorPulse)
        }
    }

    private func repaginateKeepingOffset() async {
        guard let source else { return }
        let effectiveSize = (viewportSize.width > 50 && viewportSize.height > 50) ? viewportSize : UIScreen.main.bounds.size
        let newCfg = ReaderLayoutConfig.from(settings: settings, pageSize: effectiveSize)
        self.activeConfig = newCfg
        self.pagesCache.removeAll()

        await ensureChapterPaginated(chapterIndex: currentChapterIndex, source: source, config: newCfg)
        let newPages = pagesCache[currentChapterIndex] ?? []
        let preservedIdx = NativeCoreTextPaginator.findPageIndex(containing: currentCharOffset, in: newPages)

        self.currentPageIndex = preservedIdx
        self.pageScrubber = Double(preservedIdx + 1)
        self.jumpCommand = NativePageJumpCommand(chapterIndex: currentChapterIndex, pageIndex: preservedIdx, animated: false)

        prefetchAdjacentChapters(around: currentChapterIndex, source: source, config: newCfg)
    }

    private func ensureChapterPaginated(chapterIndex: Int, source: NativeBookSource, config: ReaderLayoutConfig) async {
        guard chapterIndex >= 0 && chapterIndex < source.chapterCount else { return }
        if pagesCache[chapterIndex] != nil { return }

        let existingBlocks = blocksCache[chapterIndex]
        let computed = await Task.detached(priority: .userInitiated) { () -> ([ChapterContentBlock], [PaginatedPage]) in
            let blocks = existingBlocks ?? source.loadBlocks(at: chapterIndex)
            let pages = NativeCoreTextPaginator.paginate(blocks: blocks, chapterIndex: chapterIndex, config: config)
            return (blocks, pages)
        }.value

        if activeConfig == config {
            blocksCache[chapterIndex] = computed.0
            pagesCache[chapterIndex] = computed.1
        }
    }

    private func prefetchAdjacentChapters(around index: Int, source: NativeBookSource, config: ReaderLayoutConfig) {
        for neighbor in [index - 1, index + 1] where neighbor >= 0 && neighbor < source.chapterCount {
            if pagesCache[neighbor] == nil {
                Task {
                    await ensureChapterPaginated(chapterIndex: neighbor, source: source, config: config)
                }
            }
        }
    }

    private func adjacentPage(from page: PaginatedPage, delta: Int) -> PaginatedPage? {
        guard let source else { return nil }
        let targetPg = page.pageIndex + delta
        if let curPages = pagesCache[page.chapterIndex], curPages.indices.contains(targetPg) {
            return curPages[targetPg]
        }
        let nextChap = page.chapterIndex + (delta > 0 ? 1 : -1)
        guard nextChap >= 0 && nextChap < source.chapterCount else { return nil }
        if let neighborPages = pagesCache[nextChap], !neighborPages.isEmpty {
            return delta > 0 ? neighborPages.first : neighborPages.last
        }
        // Synchronously compute neighbor if user swiped faster than prefetch
        if let cfg = activeConfig {
            let blocks = blocksCache[nextChap] ?? source.loadBlocks(at: nextChap)
            blocksCache[nextChap] = blocks
            let pages = NativeCoreTextPaginator.paginate(blocks: blocks, chapterIndex: nextChap, config: cfg)
            pagesCache[nextChap] = pages
            return delta > 0 ? pages.first : pages.last
        }
        return nil
    }

    private func specificPage(chapterIndex: Int, pageIndex: Int) -> PaginatedPage? {
        guard let pages = pagesCache[chapterIndex], !pages.isEmpty else { return nil }
        let safeIdx = min(max(pageIndex, 0), pages.count - 1)
        return pages[safeIdx]
    }

    private func handlePageActivated(_ newPage: PaginatedPage) {
        currentChapterIndex = newPage.chapterIndex
        currentPageIndex = newPage.pageIndex
        currentCharOffset = newPage.charOffsetInChapter
        pageScrubber = Double(newPage.pageIndex + 1)
        selectedText = ""
        saveProgress()
        if let source, let cfg = activeConfig {
            prefetchAdjacentChapters(around: newPage.chapterIndex, source: source, config: cfg)
        }
    }

    private func switchToChapter(_ index: Int, targetPage: Int = 0, targetRatio: Double? = nil, keyword: String? = nil) async {
        guard let source, let cfg = activeConfig, index >= 0 && index < source.chapterCount else { return }
        await ensureChapterPaginated(chapterIndex: index, source: source, config: cfg)
        let pgs = pagesCache[index] ?? []

        var resolvedPage = min(max(targetPage, 0), max(pgs.count - 1, 0))
        if let targetRatio {
            resolvedPage = min(max(Int((targetRatio * Double(max(pgs.count - 1, 0))).rounded()), 0), max(pgs.count - 1, 0))
        } else if let keyword, let kwPage = NativeCoreTextPaginator.findPageIndex(matching: keyword, in: pgs) {
            resolvedPage = kwPage
        }

        currentChapterIndex = index
        currentPageIndex = resolvedPage
        pageScrubber = Double(resolvedPage + 1)
        currentCharOffset = pgs[safe: resolvedPage]?.charOffsetInChapter ?? 0
        flashKeyword = keyword
        jumpCommand = NativePageJumpCommand(chapterIndex: index, pageIndex: resolvedPage, animated: false)
        saveProgress()
        prefetchAdjacentChapters(around: index, source: source, config: cfg)
    }

    private func pageRatio(pageIndex: Int, total: Int) -> Double {
        guard total > 1 else { return 0 }
        return Double(pageIndex) / Double(total - 1)
    }

    private func saveProgress() {
        guard let source else { return }
        let ratio = pageRatio(pageIndex: currentPageIndex, total: currentChapterPages.count)
        ReadingProgressStore.shared.updateProgress(
            bookId: book.id,
            chapterIndex: currentChapterIndex,
            scrollRatio: ratio,
            totalChapters: max(source.chapterCount, 1),
            chapterTitle: source.chapterTitle(at: currentChapterIndex)
        )
    }

    private func performFullSearch(query: String) async -> [BookSearchHit] {
        guard let source else { return [] }
        return await Task.detached(priority: .userInitiated) {
            switch source {
            case .epub(let pkg):
                return TextBookParser.searchEPUBPackage(pkg, query: query)
            case .textChapters(let chaps):
                return TextBookParser.searchTextChapters(chaps, query: query)
            }
        }.value
    }

    private func startTTSOnCurrentPage() {
        let text = currentPageModel?.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (currentPageModel?.plainText ?? "")
            : currentChapterPlainText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        tts.startSpeaking(
            chapterText: text,
            onSentenceChange: { _ in },
            onChapterFinished: {
                guard let source else {
                    tts.stop()
                    return
                }
                if let cur = currentPageModel, let next = adjacentPage(from: cur, delta: 1) {
                    jumpCommand = NativePageJumpCommand(chapterIndex: next.chapterIndex, pageIndex: next.pageIndex, animated: settings.pageTurnStyle != .none)
                    handlePageActivated(next)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        if tts.isSpeaking && !tts.isPaused {
                            startTTSOnCurrentPage()
                        }
                    }
                } else if currentChapterIndex + 1 < source.chapterCount {
                    Task {
                        await switchToChapter(currentChapterIndex + 1, targetPage: 0)
                        if tts.isSpeaking && !tts.isPaused {
                            startTTSOnCurrentPage()
                        }
                    }
                } else {
                    tts.stop()
                }
            }
        )
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
