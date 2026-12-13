import SwiftUI

struct BookshelfView: View {
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var downloadManager: DownloadManager
    @EnvironmentObject private var readingProgressStore: ReadingProgressStore

    @State private var shelfQuery: String = ""
    @State private var selectedTag: String = "全部"
    @State private var isGridLayout: Bool = true
    @State private var showImporter: Bool = false
    @State private var activeReadingBook: DownloadedBook?
    @State private var editingTagsBook: DownloadedBook?
    @State private var selectedShareBook: DownloadedBook?
    @State private var selectedPreviewBook: DownloadedBook?

    private var accent: Color {
        sourceStore.currentTheme.primaryColor
    }

    private var availableTags: [String] {
        var tags = ["全部", "在读", "未读"]
        let custom = Set(downloadManager.shelf.flatMap { $0.tags }).sorted()
        tags.append(contentsOf: custom)
        return tags
    }

    private var filteredShelf: [DownloadedBook] {
        var list = downloadManager.shelf
        switch selectedTag {
        case "全部":
            break
        case "在读":
            list = list.filter { readingProgressStore.progress(for: $0.id) != nil }
        case "未读":
            list = list.filter { readingProgressStore.progress(for: $0.id) == nil }
        default:
            list = list.filter { $0.tags.contains(selectedTag) }
        }

        let trimmed = shelfQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return list }
        let lower = trimmed.lowercased()
        return list.filter {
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
                    tagFilterStrip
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
                                HapticEngine.shared.play(.glassTap)
                                activeReadingBook = book
                            } onEditTags: {
                                editingTagsBook = book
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
                                HapticEngine.shared.play(.glassTap)
                                activeReadingBook = book
                            } onEditTags: {
                                editingTagsBook = book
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
        .sheet(isPresented: $showImporter) {
            DocumentPickerSheet { urls in
                showImporter = false
                guard !urls.isEmpty else { return }
                Task {
                    for url in urls {
                        await downloadManager.importExternalFileAsync(from: url, sourceName: "本地文件导入")
                    }
                }
            }
        }
        .fullScreenCover(item: $activeReadingBook) { book in
            BookReaderContainerView(book: book)
        }
        .sheet(item: $editingTagsBook) { book in
            TagEditorSheet(book: book, accent: accent) { newTags in
                downloadManager.updateTags(for: book.id, tags: newTags)
            }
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
                    HapticEngine.shared.play(.pillSwitch)
                    withAnimation(.easeOut(duration: 0.2)) {
                        isGridLayout.toggle()
                    }
                } label: {
                    Image(systemName: isGridLayout ? "list.bullet" : "square.grid.2x2")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 36, height: 36)
                        .liquidGlassCapsule(tintOpacity: 0.08)
                }
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.92))

                Button {
                    HapticEngine.shared.play(.glassTap)
                    showImporter = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(accent)
                        .frame(width: 36, height: 36)
                        .liquidGlassCapsule(tint: accent, tintOpacity: 0.14)
                }
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.92))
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
                    HapticEngine.shared.play(.softTick)
                    shelfQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.9))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlassCapsule(tintOpacity: 0.06)
    }

    private var tagFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableTags, id: \.self) { tag in
                    let active = selectedTag == tag
                    Button {
                        HapticEngine.shared.play(.pillSwitch)
                        selectedTag = tag
                    } label: {
                        Text(tag)
                            .font(.system(size: 12, weight: active ? .bold : .medium, design: .rounded))
                            .foregroundStyle(active ? .black : .white.opacity(0.75))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                active ? AnyShapeStyle(accent) : AnyShapeStyle(Color.white.opacity(0.08)),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(LiquidGlassButtonStyle(scale: 0.95))
                }
            }
        }
    }

    private var emptyShelfCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "books.vertical")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(accent.opacity(0.85))

            Text(shelfQuery.isEmpty ? "书架还是空的" : "未找到匹配的本地书籍")
                .font(.system(size: 16, weight: .semibold, design: .serif))
                .foregroundStyle(.white)

            Text("在「探索」页下载电子书、通过网页检索拦截下载，或点击下方按钮导入手机本地 EPUB / PDF / TXT 文件。")
                .font(.system(size: 13, design: .rounded))
                .foregroundStyle(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)

            if shelfQuery.isEmpty {
                Button {
                    HapticEngine.shared.play(.glassTap)
                    showImporter = true
                } label: {
                    Text("导入本地电子书")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(accent, in: Capsule())
                }
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.95))
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 20)
        .liquidGlassCard(cornerRadius: 24)
    }
}

// MARK: - Grid & List Cards

private struct ShelfGridCard: View {
    let book: DownloadedBook
    let progress: BookReadingProgress?
    let accent: Color
    let onRead: () -> Void
    let onEditTags: () -> Void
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
            .liquidGlassCard(cornerRadius: 20, tintOpacity: 0.055)
        }
        .buttonStyle(LiquidGlassButtonStyle(scale: 0.97))
        .contextMenu {
            Button(action: onRead) {
                Label("软件内直接阅读", systemImage: "book.fill")
            }
            Button(action: onEditTags) {
                Label("管理分类标签", systemImage: "tag")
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
    let onEditTags: () -> Void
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
            .liquidGlassCard(cornerRadius: 18, tintOpacity: 0.055)
        }
        .buttonStyle(LiquidGlassButtonStyle(scale: 0.98))
        .contextMenu {
            Button(action: onRead) {
                Label("软件内直接阅读", systemImage: "book.fill")
            }
            Button(action: onEditTags) {
                Label("管理分类标签", systemImage: "tag")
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

private struct TagEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let book: DownloadedBook
    let accent: Color
    let onSave: ([String]) -> Void

    @State private var tagsText: String
    private let presets = ["小说", "文学", "历史", "哲学", "技术", "收藏"]

    init(book: DownloadedBook, accent: Color, onSave: @escaping ([String]) -> Void) {
        self.book = book
        self.accent = accent
        self.onSave = onSave
        _tagsText = State(initialValue: book.tags.joined(separator: ", "))
    }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button("取消") { dismiss() }
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text("管理分类标签")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("保存") {
                        let parsed = tagsText
                            .replacingOccurrences(of: "，", with: ",")
                            .split(separator: ",")
                            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                        onSave(parsed)
                        HapticEngine.shared.play(.downloadComplete)
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                }
                .padding(.top, 18)

                Text(book.title)
                    .font(.system(size: 14, weight: .semibold, design: .serif))
                    .foregroundStyle(.white.opacity(0.85))

                TextField("多个标签用逗号分隔（例如：文学, 经典）", text: $tagsText)
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(.white)
                    .tint(accent)
                    .padding(14)
                    .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.06)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets, id: \.self) { p in
                            Button("+ \(p)") {
                                let cur = tagsText.trimmingCharacters(in: .whitespacesAndNewlines)
                                tagsText = cur.isEmpty ? p : "\(cur), \(p)"
                                HapticEngine.shared.play(.softTick)
                            }
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .liquidGlassCard(cornerRadius: 14, tint: accent, tintOpacity: 0.1)
                        }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 20)
        }
        .presentationDetents([.height(290)])
    }
}
