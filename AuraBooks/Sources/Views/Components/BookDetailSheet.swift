import SwiftUI

struct BookDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var downloadManager: DownloadManager

    let book: BookItem

    @State private var resolvedLinks: [BookDownloadLink] = []
    @State private var isResolvingIA: Bool = false
    @State private var activeWebContext: WebLaunchContext?
    @State private var readingBook: DownloadedBook?
    @State private var shareFileURL: URL?

    struct WebLaunchContext: Identifiable {
        let id = UUID()
        let engine: WebSearchEngineItem
        let query: String
        let overrideURL: URL?
    }

    private var accent: Color {
        sourceStore.currentTheme.primaryColor
    }

    private var displayLinks: [BookDownloadLink] {
        resolvedLinks.isEmpty ? book.links : resolvedLinks
    }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Spacer()
                        Capsule()
                            .fill(Color.white.opacity(0.28))
                            .frame(width: 40, height: 4)
                        Spacer()
                    }
                    .padding(.top, 10)

                    // Cover + Title hero
                    HStack(alignment: .top, spacing: 16) {
                        BookCoverView(
                            title: book.title,
                            author: book.author,
                            coverURL: book.coverURL,
                            cornerRadius: 16
                        )
                        .frame(width: 112, height: 160)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(book.sourceName)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .liquidGlassCard(cornerRadius: 14, tint: accent, tintOpacity: 0.14)

                            Text(book.title)
                                .font(.system(size: 20, weight: .bold, design: .serif))
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(book.author)
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.72))

                            HStack(spacing: 8) {
                                if let lang = book.language {
                                    metaChip(lang)
                                }
                                if let year = book.year {
                                    metaChip(year)
                                }
                                if let note = book.popularityNote {
                                    metaChip(note)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }

                    // Download & Action Section
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            GlassSectionHeader(title: "获取与下载")
                            if isResolvingIA {
                                ProgressView()
                                    .tint(accent)
                                    .scaleEffect(0.75)
                            }
                        }

                        if let wsTitle = book.wikisourceTitle {
                            wikisourceActionRow(title: wsTitle)
                        }

                        if displayLinks.isEmpty && book.wikisourceTitle == nil {
                            Text(isResolvingIA ? "正在探测档案馆可用电子书格式..." : "当前书目未提供直链文件，可通过下方网页搜索引擎查找资源。")
                                .font(.system(size: 13, design: .rounded))
                                .foregroundStyle(.white.opacity(0.65))
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .liquidGlassCard(cornerRadius: 16)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(displayLinks) { link in
                                    linkActionRow(link)
                                }
                            }
                        }
                    }

                    // Summary
                    if !book.summary.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            GlassSectionHeader(title: "内容简介")
                            Text(book.summary)
                                .font(.system(size: 14, weight: .regular, design: .rounded))
                                .lineSpacing(5)
                                .foregroundStyle(.white.opacity(0.84))
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .liquidGlassCard(cornerRadius: 18)
                        }
                    }

                    // Quick Web Search Fallback for this book
                    if !sourceStore.enabledWebEngines.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            GlassSectionHeader(title: "通过网页源检索此书", trailing: "支持拦截下载")

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(sourceStore.enabledWebEngines) { engine in
                                        Button {
                                            HapticEngine.shared.play(.searchLaunch)
                                            activeWebContext = WebLaunchContext(
                                                engine: engine,
                                                query: book.title,
                                                overrideURL: nil
                                            )
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: engine.iconSystemName)
                                                    .font(.system(size: 12, weight: .semibold))
                                                Text(engine.name)
                                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                            }
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .liquidGlassCard(cornerRadius: 20, tint: .white, tintOpacity: 0.08)
                                        }
                                        .buttonStyle(LiquidGlassButtonStyle(scale: 0.95))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 36)
            }
        }
        .task {
            resolvedLinks = book.links
            if let iaId = book.archiveIdentifier {
                isResolvingIA = true
                let realFiles = await BookSearchService.fetchInternetArchiveFiles(identifier: iaId)
                isResolvingIA = false
                if !realFiles.isEmpty {
                    let webLinks = book.links.filter { !$0.format.isDirectDownloadable }
                    resolvedLinks = realFiles + webLinks
                }
            }
        }
        .sheet(item: $activeWebContext) { ctx in
            GlassWebSearchSheet(
                initialEngine: ctx.engine,
                query: ctx.query,
                overrideURL: ctx.overrideURL
            )
        }
        .fullScreenCover(item: $readingBook) { book in
            BookReaderContainerView(book: book)
        }
        .sheet(isPresented: Binding(
            get: { shareFileURL != nil },
            set: { if !$0 { shareFileURL = nil } }
        )) {
            if let shareFileURL {
                ActivityShareSheet(items: [shareFileURL])
            }
        }
    }

    @ViewBuilder
    private func wikisourceActionRow(title: String) -> some View {
        let localBook = downloadManager.isDownloaded(bookTitle: title, format: .txt)
        let progress = downloadManager.activeTasks["wikisource://\(title)"]

        Button {
            if let localBook {
                HapticEngine.shared.play(.glassTap)
                readingBook = localBook
            } else if progress == nil {
                downloadManager.downloadWikisourceText(title: title, author: book.author)
            }
        } label: {
            HStack(spacing: 12) {
                Text("TXT")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(BookFormatKind.txt.badgeColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(BookFormatKind.txt.badgeColor.opacity(0.16), in: Capsule())

                VStack(alignment: .leading, spacing: 2) {
                    if localBook != nil {
                        Text("已存入书架 · 点击立即阅读")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(accent)
                    } else if progress != nil {
                        Text("正在提取中文维基文库全文...")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    } else {
                        Text("直接下载全文 TXT（维基文库）")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    Text("zh.wikisource.org")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                }

                Spacer()

                if let progress {
                    ProgressView(value: progress)
                        .progressViewStyle(.circular)
                        .tint(accent)
                } else if localBook != nil {
                    Image(systemName: "book.pages.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(accent)
                } else {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .liquidGlassCard(cornerRadius: 16, tint: accent, tintOpacity: localBook != nil ? 0.14 : 0.08)
        }
        .buttonStyle(LiquidGlassButtonStyle(scale: 0.98))
    }

    @ViewBuilder
    private func linkActionRow(_ link: BookDownloadLink) -> some View {
        let localBook = downloadManager.isDownloaded(bookTitle: book.title, format: link.format)
        let progress = downloadManager.progress(for: link.url)

        Button {
            if !link.format.isDirectDownloadable {
                HapticEngine.shared.play(.glassTap)
                let fallbackEngine = sourceStore.enabledWebEngines.first
                    ?? WebSearchEngineItem(name: book.sourceName, urlTemplate: link.url.absoluteString)
                activeWebContext = WebLaunchContext(
                    engine: fallbackEngine,
                    query: book.title,
                    overrideURL: link.url
                )
            } else if let localBook {
                HapticEngine.shared.play(.glassTap)
                readingBook = localBook
            } else if progress == nil {
                downloadManager.startDownload(book: book, link: link)
            }
        } label: {
            HStack(spacing: 12) {
                Text(link.format.badgeText)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(link.format.badgeColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(link.format.badgeColor.opacity(0.16), in: Capsule())

                VStack(alignment: .leading, spacing: 2) {
                    if !link.format.isDirectDownloadable {
                        Text("在内置浏览器中打开原网页")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    } else if localBook != nil {
                        Text("已存入书架 · 点击立即阅读")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(accent)
                    } else if let progress {
                        Text("正在下载 \(Int(progress * 100))%...")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    } else {
                        let sizeSuffix = link.fileSizeLabel.map { " (\($0))" } ?? ""
                        Text("下载 \(link.format.badgeText)\(sizeSuffix) 到本地书架")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }

                    Text(link.label == link.format.badgeText ? (link.url.host ?? link.url.absoluteString) : link.label)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                }

                Spacer()

                if let progress {
                    ProgressView(value: progress)
                        .progressViewStyle(.circular)
                        .tint(accent)
                } else if localBook != nil {
                    Image(systemName: "book.pages.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(accent)
                } else if !link.format.isDirectDownloadable {
                    Image(systemName: "safari")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.75))
                } else {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.88))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .liquidGlassCard(cornerRadius: 16, tint: localBook != nil ? accent : .white, tintOpacity: localBook != nil ? 0.12 : 0.05)
        }
        .buttonStyle(LiquidGlassButtonStyle(scale: 0.98))
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.74))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.08), in: Capsule())
    }
}
