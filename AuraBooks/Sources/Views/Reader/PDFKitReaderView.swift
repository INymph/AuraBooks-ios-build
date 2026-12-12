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

    let book: DownloadedBook

    @State private var document: PDFDocument?
    @State private var isLoading: Bool = true
    @State private var outlines: [PDFOutlineEntry] = []
    @State private var currentPage: Int = 0
    @State private var totalPages: Int = 1
    @State private var sliderValue: Double = 1
    @State private var isPagedMode: Bool = false
    @State private var pageJump: PDFPageJump?

    @State private var showChrome: Bool = true
    @State private var showTOC: Bool = false
    @State private var showShare: Bool = false

    private var accent: Color { sourceStore.currentTheme.primaryColor }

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
                    ReaderTopGlassBar(
                        title: book.title,
                        subtitle: "第 \(currentPage + 1) / \(max(totalPages, 1)) 页",
                        isDark: true,
                        accent: accent,
                        showTOCButton: !outlines.isEmpty,
                        showTypographyButton: false,
                        onClose: { dismiss() },
                        onTOC: { showTOC = true },
                        onTypography: {},
                        onShare: { showShare = true }
                    )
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
        .sheet(isPresented: $showTOC) {
            PDFTOCSheet(entries: outlines, currentPage: currentPage, accent: accent) { targetPage in
                pageJump = PDFPageJump(pageIndex: targetPage)
                showTOC = false
            }
        }
        .sheet(isPresented: $showShare) {
            ActivityShareSheet(items: [book.fileURL])
        }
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
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.94))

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
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.94))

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
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.94))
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

// MARK: - PDF Outline TOC Sheet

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

// MARK: - PDFView UIViewRepresentable (Loop-Safe)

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
