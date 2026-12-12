import SwiftUI
import UniformTypeIdentifiers

struct BookshelfView: View {
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var downloadManager: DownloadManager
    @EnvironmentObject private var readingProgressStore: ReadingProgressStore

    @State private var shelfQuery: String = ""
    @State private var isGridLayout: Bool = true
    @State private var showImporter: Bool = false
    @State private var activeReadingBook: DownloadedBook?
    @State private var selectedShareBook: DownloadedBook?
    @State private var selectedPreviewBook: DownloadedBook?

    private var accent: Color {
        sourceStore.currentTheme.primaryColor
    }

    private var filteredShelf: [DownloadedBook] {
        let trimmed = shelfQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return downloadManager.shelf }
        let lower = trimmed.lowercased()
        return downloadManager.shelf.filter {
            $0.title.lowercased().contains(lower) || $0.author.lowercased().contains(lower)
        }
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                headerBar

                if !downloadManager.shelf.isEmpty {
                    shelfSearchBar
                }

                if filteredShelf.isEmpty {
                    emptyShelfCard
                } else if isGridLayout {
                    LazyVGrid(columns: gridColumns, spacing: 14) {
                        ForEach(filteredShelf) { book in
                            ShelfGridCard(
                                book: book,
                                progress: readingProgressStore.progress(for: book.id),
                                accent: accent
                            ) {
                                activeReadingBook = book
                            } onShare: {
                                selectedShareBook = book
                            } onPreview: {
                                selectedPreviewBook = book
                            } onDelete: {
                                readingProgressStore.removeProgress(for: book.id)
                                downloadManager.removeBook(book)
                            }
                        }
                    }
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredShelf) { book in
                            ShelfListRow(
                                book: book,
                                progress: readingProgressStore.progress(for: book.id),
                                accent: accent
                            ) {
                                activeReadingBook = book
                            } onShare: {
                                selectedShareBook = book
                            } onPreview: {
                                selectedPreviewBook = book
                            } onDelete: {
                                readingProgressStore.removeProgress(for: book.id)
                                downloadManager.removeBook(book)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                // 放主线程下一步做，别在 picker 回调里同步拷贝大文件
                Task { @MainActor in
                    let outcome = downloadManager.importPicked(urls: urls)
                    if outcome.imported == 0, let first = outcome.failures.first {
                        HapticEngine.shared.play(.errorPulse)
                        downloadManager.showToast("导入失败：\(first)")
                    }
                }
            case .failure(let error):
                downloadManager.showToast("打开文件选择器失败：\(error.localizedDescription)")
            }
        }
        .fullScreenCover(item: $activeReadingBook) { book in
            BookReaderContainerView(book: book)
        }
        .sheet(item: $selectedShareBook) { book in
            ActivityShareSheet(items: [book.fileURL])
        }
        .sheet(item: $selectedPreviewBook) { book in
            QuickLookSheet(fileURL: book.fileURL)
        }
    }

    private var headerBar: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("我的书架")
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                Text("共 \(downloadManager.shelf.count) 本本地电子书 · 点击封面直接开读")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        isGridLayout.toggle()
                    }
                } label: {
                    Image(systemName: isGridLayout ? "list.bullet" : "square.grid.2x2")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 36, height: 36)
                        .liquidGlassCapsule(tintOpacity: 0.08)
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .pillSwitch, scale: 0.92))

                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(accent)
                        .frame(width: 36, height: 36)
                        .liquidGlassCapsule(tint: accent, tintOpacity: 0.14)
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.92))
            }
        }
    }

    private var shelfSearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
            TextField("筛选书架中的书籍...", text: $shelfQuery)
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(.white)
                .tint(accent)
            if !shelfQuery.isEmpty {
                Button {
                    shelfQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.9))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlassCapsule(tintOpacity: 0.06)
    }

    private var emptyShelfCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "books.vertical")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(accent.opacity(0.85))

            Text(shelfQuery.isEmpty ? "书架还是空的" : "未找到匹配的本地书籍")
                .font(.system(size: 16, weight: .semibold, design: .serif))
                .foregroundStyle(.white)

            Text("在「探索」页下载电子书、通过网页检索拦截下载，或点击右上角「+」导入本地 EPUB / PDF 文件。")
                .font(.system(size: 13, design: .rounded))
                .foregroundStyle(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)

            if shelfQuery.isEmpty {
                Button {
                    showImporter = true
                } label: {
                    Text("导入本地电子书")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(accent, in: Capsule())
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.95))
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 20)
        .liquidGlass(cornerRadius: 24)
    }
}

// MARK: - Grid & List Cards

private struct ShelfGridCard: View {
    let book: DownloadedBook
    let progress: BookReadingProgress?
    let accent: Color
    let onRead: () -> Void
    let onShare: () -> Void
    let onPreview: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onRead) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topTrailing) {
                    BookCoverView(
                        title: book.title,
                        author: book.author,
                        coverURL: book.coverURL,
                        cornerRadius: 14
                    )
                    .frame(height: 184)
                    .frame(maxWidth: .infinity)

                    Text(book.format)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(8)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(book.title)
                        .font(.system(size: 13, weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack {
                        Text(book.formattedSize)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Text(progress.map { "继续 · \($0.overallPercentage)%" } ?? "立即阅读")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(accent)
                    }
                }
            }
            .padding(10)
            .liquidGlass(cornerRadius: 20, tintOpacity: 0.055)
        }
        .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.97))
        .contextMenu {
            Button(action: onRead) {
                Label("软件内直接阅读", systemImage: "book.fill")
            }
            Button(action: onShare) {
                Label("发送到「图书」/ 分享", systemImage: "square.and.arrow.up")
            }
            Button(action: onPreview) {
                Label("快速预览 (PDF/TXT)", systemImage: "eye")
            }
            Button(role: .destructive, action: onDelete) {
                Label("从书架删除", systemImage: "trash")
            }
        }
    }
}

private struct ShelfListRow: View {
    let book: DownloadedBook
    let progress: BookReadingProgress?
    let accent: Color
    let onRead: () -> Void
    let onShare: () -> Void
    let onPreview: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onRead) {
            HStack(spacing: 14) {
                BookCoverView(
                    title: book.title,
                    author: book.author,
                    coverURL: book.coverURL,
                    cornerRadius: 10
                )
                .frame(width: 52, height: 74)

                VStack(alignment: .leading, spacing: 5) {
                    Text(book.title)
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text("\(book.author) · \(book.format) · \(book.formattedSize)")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                    if let progress {
                        Text("已读 \(progress.overallPercentage)% · \(progress.chapterTitle)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Image(systemName: "book.pages.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(accent)
            }
            .padding(12)
            .liquidGlass(cornerRadius: 18, tintOpacity: 0.055)
        }
        .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.98))
        .contextMenu {
            Button(action: onRead) {
                Label("软件内直接阅读", systemImage: "book.fill")
            }
            Button(action: onShare) {
                Label("发送到「图书」/ 分享", systemImage: "square.and.arrow.up")
            }
            Button(action: onPreview) {
                Label("快速预览", systemImage: "eye")
            }
            Button(role: .destructive, action: onDelete) {
                Label("删除", systemImage: "trash")
            }
        }
    }
}
