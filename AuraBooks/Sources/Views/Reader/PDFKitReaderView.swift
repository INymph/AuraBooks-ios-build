import SwiftUI
import PDFKit

private struct PDFOutlineEntry: Identifiable {
    let id = UUID()
    let title: String
    let pageIndex: Int
    let depth: Int
}

private struct PDFPageJump: Equatable {
    let id = UUID()
    let pageIndex: Int
}

struct PDFKitReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sourceStore: SourceStore
    @ObservedObject private var tts = TTSManager.shared

    let book: DownloadedBook

    @State private var document: PDFDocument?
    @State private var isLoading: Bool = true
    @State private var outlines: [PDFOutlineEntry] = []
    @State private var currentPage: Int = 0
    @State private var totalPages: Int = 1
    @State private var sliderValue: Double = 1
    @State private var isPagedMode: Bool = false
    @State private var pageJump: PDFPageJump?

    @State private var showChrome: Bool = false
    @State private var showTOC: Bool = false
    @State private var showSearch: Bool = false
    @State private var showTTSPanel: Bool = false
    @State private var showAICompanion: Bool = false
    @State private var showShare: Bool = false

    private var accent: Color { sourceStore.currentTheme.primaryColor }

    private var currentPageText: String {
        document?.page(at: currentPage)?.string ?? ""
    }

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.05, blue: 0.09)
                .ignoresSafeArea()

            if isLoading {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(accent)
                        .scaleEffect(1.15)
                    Text("正在打开 PDF 文档...")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                }
            } else if let document {
                PDFViewRepresentable(
                    document: document,
                    isPagedMode: isPagedMode,
                    pageJump: pageJump,
                    onPageChanged: { pageIndex in
                        if currentPage != pageIndex {
                            currentPage = pageIndex
                            sliderValue = Double(pageIndex + 1)
                        }
                        ReadingProgressStore.shared.updateProgress(
                            bookId: book.id,
                            chapterIndex: pageIndex,
                            scrollRatio: 1.0,
                            totalChapters: max(document.pageCount, 1),
                            chapterTitle: "第 \(pageIndex + 1) 页"
                        )
                    },
                    onTapToggleChrome: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showChrome.toggle()
                        }
                        HapticEngine.shared.play(.softTick)
                    }
                )
                .ignoresSafeArea()
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "doc.richtext")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(accent)
                    Text("无法解析该 PDF 文档")
                        .font(.system(size: 14, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                    Button("关闭") { dismiss() }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .liquidGlassCapsule(tintOpacity: 0.08)
                }
            }

            if showChrome, document != nil {
                VStack {
                    topBar
                        .padding(.horizontal, 14)
                        .padding(.top, 8)

                    Spacer()

                    bottomPDFBar
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await loadPDFAsync()
        }
        .onDisappear {
            tts.stop()
        }
        .sheet(isPresented: $showTOC) {
            PDFTOCSheet(entries: outlines, currentPage: currentPage, accent: accent) { targetPage in
                pageJump = PDFPageJump(pageIndex: targetPage)
                showTOC = false
            }
        }
        .sheet(isPresented: $showSearch) {
            ReaderSearchSheet(
                bookTitle: book.title,
                runSearch: { query in
                    searchPDF(query: query)
                },
                onSelectHit: { hit in
                    pageJump = PDFPageJump(pageIndex: hit.chapterIndex)
                }
            )
        }
        .sheet(isPresented: $showTTSPanel) {
            TTSControlPanel {
                startTTSOnCurrentPDFPage()
            }
        }
        .sheet(isPresented: $showAICompanion) {
            AICompanionSheet(
                bookTitle: book.title,
                chapterTitle: "第 \(currentPage + 1) / \(totalPages) 页",
                contextText: currentPageText
            )
        }
        .sheet(isPresented: $showShare) {
            ActivityShareSheet(items: [book.fileURL])
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                HapticEngine.shared.play(.glassTap)
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.08), in: Circle())
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(book.title)
                    .font(.system(size: 13, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("第 \(currentPage + 1) / \(max(totalPages, 1)) 页")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !outlines.isEmpty {
                Button {
                    HapticEngine.shared.play(.glassTap)
                    showTOC = true
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                }
            }

            Button {
                HapticEngine.shared.play(.glassTap)
                showSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
            }

            Button {
                HapticEngine.shared.play(.glassTap)
                if !tts.isSpeaking { startTTSOnCurrentPDFPage() }
                showTTSPanel = true
            } label: {
                Image(systemName: tts.isSpeaking ? "headphones.circle.fill" : "headphones")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tts.isSpeaking ? accent : .white)
                    .frame(width: 32, height: 32)
            }

            Button {
                HapticEngine.shared.play(.glassTap)
                showAICompanion = true
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 32, height: 32)
            }

            Button {
                HapticEngine.shared.play(.softTick)
                showShare = true
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .liquidGlassCapsule(tintOpacity: 0.1)
    }

    private var bottomPDFBar: some View {
        VStack(spacing: 8) {
            if totalPages > 1 {
                HStack(spacing: 10) {
                    Text("\(Int(sliderValue))")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                        .frame(width: 34, alignment: .trailing)

                    Slider(
                        value: $sliderValue,
                        in: 1...Double(totalPages),
                        step: 1
                    ) { editing in
                        if !editing {
                            let target = max(0, min(totalPages - 1, Int(sliderValue) - 1))
                            pageJump = PDFPageJump(pageIndex: target)
                            HapticEngine.shared.play(.pillSwitch)
                        }
                    }
                    .tint(accent)

                    Text("\(totalPages)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 34, alignment: .leading)
                }
            }

            HStack(spacing: 12) {
                Button {
                    if currentPage > 0 {
                        pageJump = PDFPageJump(pageIndex: currentPage - 1)
                        HapticEngine.shared.play(.softTick)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("上一页")
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(currentPage > 0 ? .white : .white.opacity(0.3))
                }
                .disabled(currentPage <= 0)

                Spacer()

                Button {
                    isPagedMode.toggle()
                    HapticEngine.shared.play(.pillSwitch)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isPagedMode ? "book.pages" : "scroll")
                        Text(isPagedMode ? "翻页模式" : "连续滚动")
                    }
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(accent.opacity(0.15), in: Capsule())
                }

                Spacer()

                Button {
                    if currentPage + 1 < totalPages {
                        pageJump = PDFPageJump(pageIndex: currentPage + 1)
                        HapticEngine.shared.play(.softTick)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("下一页")
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(currentPage + 1 < totalPages ? accent : .white.opacity(0.3))
                }
                .disabled(currentPage + 1 >= totalPages)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .liquidGlass(cornerRadius: 22, tint: .white, tintOpacity: 0.08)
    }

    private func loadPDFAsync() async {
        let fileURL = book.fileURL
        let result = await Task.detached(priority: .userInitiated) { () -> (PDFDocument?, [PDFOutlineEntry]) in
            guard let doc = PDFDocument(url: fileURL) else { return (nil, []) }
            var collected: [PDFOutlineEntry] = []
            if let root = doc.outlineRoot {
                Self.collectOutline(node: root, depth: 0, doc: doc, into: &collected)
            }
            return (doc, collected)
        }.value

        isLoading = false
        guard let doc = result.0 else {
            HapticEngine.shared.play(.errorPulse)
            return
        }

        document = doc
        outlines = result.1
        totalPages = max(doc.pageCount, 1)

        if let saved = ReadingProgressStore.shared.progress(for: book.id),
           saved.chapterIndex > 0 && saved.chapterIndex < doc.pageCount {
            currentPage = saved.chapterIndex
            sliderValue = Double(saved.chapterIndex + 1)
            pageJump = PDFPageJump(pageIndex: saved.chapterIndex)
        }
    }

    private func searchPDF(query: String) -> [BookSearchHit] {
        guard let document else { return [] }
        let selections = document.findString(query, withOptions: [.caseInsensitive])
        var hits: [BookSearchHit] = []
        for sel in selections.prefix(60) {
            guard let page = sel.pages.first else { continue }
            let idx = document.index(for: page)
            guard idx != NSNotFound else { continue }
            let pageStr = page.string ?? ""
            let snippet: String
            if let range = pageStr.range(of: query, options: .caseInsensitive) {
                let s = pageStr.index(range.lowerBound, offsetBy: -20, limitedBy: pageStr.startIndex) ?? pageStr.startIndex
                let e = pageStr.index(range.upperBound, offsetBy: 40, limitedBy: pageStr.endIndex) ?? pageStr.endIndex
                snippet = String(pageStr[s..<e]).replacingOccurrences(of: "\n", with: " ")
            } else {
                snippet = sel.string ?? query
            }
            hits.append(BookSearchHit(chapterIndex: idx, chapterTitle: "第 \(idx + 1) 页", snippet: snippet, keyword: query))
        }
        return hits
    }

    private func startTTSOnCurrentPDFPage() {
        let text = currentPageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        tts.startSpeaking(
            chapterText: text,
            onSentenceChange: { _ in },
            onChapterFinished: {
                if currentPage + 1 < totalPages {
                    let next = currentPage + 1
                    pageJump = PDFPageJump(pageIndex: next)
                    currentPage = next
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        startTTSOnCurrentPDFPage()
                    }
                } else {
                    tts.stop()
                }
            }
        )
    }

    private nonisolated static func collectOutline(node: PDFOutline, depth: Int, doc: PDFDocument, into list: inout [PDFOutlineEntry]) {
        for i in 0..<node.numberOfChildren {
            guard let child = node.child(at: i) else { continue }
            if let label = child.label?.trimmingCharacters(in: .whitespacesAndNewlines),
               !label.isEmpty,
               let page = child.destination?.page {
                let pageIdx = doc.index(for: page)
                if pageIdx != NSNotFound {
                    list.append(PDFOutlineEntry(title: label, pageIndex: pageIdx, depth: depth))
                }
            }
            collectOutline(node: child, depth: depth + 1, doc: doc, into: &list)
        }
    }
}

private struct PDFTOCSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entries: [PDFOutlineEntry]
    let currentPage: Int
    let accent: Color
    let onSelect: (Int) -> Void

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 14) {
                HStack {
                    Text("PDF 目录（\(entries.count)）")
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
                        ForEach(entries) { entry in
                            let isCurrent = entry.pageIndex == currentPage
                            Button {
                                HapticEngine.shared.play(.pillSwitch)
                                onSelect(entry.pageIndex)
                            } label: {
                                HStack {
                                    Text(entry.title)
                                        .font(.system(size: 13, weight: isCurrent ? .bold : .medium, design: .rounded))
                                        .foregroundStyle(isCurrent ? accent : .white.opacity(0.88))
                                        .padding(.leading, CGFloat(min(entry.depth, 3) * 14))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    Text("P.\(entry.pageIndex + 1)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.45))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .liquidGlassCard(cornerRadius: 14, tint: isCurrent ? accent : .white, tintOpacity: isCurrent ? 0.14 : 0.04)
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

private struct PDFViewRepresentable: UIViewRepresentable {
    let document: PDFDocument
    let isPagedMode: Bool
    let pageJump: PDFPageJump?

    let onPageChanged: (Int) -> Void
    let onTapToggleChrome: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPageChanged: onPageChanged, onTapToggleChrome: onTapToggleChrome)
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.document = document
        pdfView.autoScales = true
        pdfView.backgroundColor = UIColor(red: 0.04, green: 0.05, blue: 0.09, alpha: 1.0)
        applyLayout(to: pdfView, paged: isPagedMode)
        context.coordinator.lastPagedMode = isPagedMode
        context.coordinator.observe(pdfView: pdfView)

        if let jump = pageJump, let page = document.page(at: jump.pageIndex) {
            context.coordinator.lastHandledJumpId = jump.id
            pdfView.go(to: page)
        }

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        tap.cancelsTouchesInView = false
        pdfView.addGestureRecognizer(tap)

        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        if context.coordinator.lastPagedMode != isPagedMode {
            context.coordinator.lastPagedMode = isPagedMode
            applyLayout(to: pdfView, paged: isPagedMode)
        }

        if let jump = pageJump,
           context.coordinator.lastHandledJumpId != jump.id,
           let page = document.page(at: jump.pageIndex) {
            context.coordinator.lastHandledJumpId = jump.id
            pdfView.go(to: page)
        }
    }

    private func applyLayout(to pdfView: PDFView, paged: Bool) {
        if paged {
            pdfView.displayDirection = .horizontal
            pdfView.displayMode = .singlePage
            pdfView.usePageViewController(true)
        } else {
            pdfView.usePageViewController(false)
            pdfView.displayDirection = .vertical
            pdfView.displayMode = .singlePageContinuous
        }
    }

    final class Coordinator: NSObject {
        var lastPagedMode: Bool = false
        var lastHandledJumpId: UUID?
        private weak var pdfView: PDFView?
        private var observer: NSObjectProtocol?
        private let onPageChanged: (Int) -> Void
        private let onTapToggleChrome: () -> Void

        init(onPageChanged: @escaping (Int) -> Void, onTapToggleChrome: @escaping () -> Void) {
            self.onPageChanged = onPageChanged
            self.onTapToggleChrome = onTapToggleChrome
        }

        func observe(pdfView: PDFView) {
            self.pdfView = pdfView
            observer = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                guard let self,
                      let pdfView = self.pdfView,
                      let doc = pdfView.document,
                      let current = pdfView.currentPage else { return }
                let idx = doc.index(for: current)
                if idx != NSNotFound {
                    self.onPageChanged(idx)
                }
            }
        }

        @objc func handleTap() {
            onTapToggleChrome()
        }

        deinit {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
            }
        }
    }
}
