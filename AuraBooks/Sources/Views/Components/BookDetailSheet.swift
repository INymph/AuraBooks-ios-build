import SwiftUI

struct BookDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var downloadManager: DownloadManager

    let book: BookItem

    @State private var activeWebContext: WebLaunchContext?
    @State private var readingBook: DownloadedBook?
    @State private var shareFileURL: URL?
    @State private var resolving = false
    @State private var notice: String?

    struct WebLaunchContext: Identifiable {
        let id = UUID()
        let engine: WebSearchEngineItem
        let query: String
        let overrideURL: URL?
    }

    private var accent: Color {
        sourceStore.currentTheme.primaryColor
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
                        .shadow(color: accent.opacity(0.22), radius: 18, x: 0, y: 10)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(book.sourceName)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .liquidGlassCapsule(tint: accent, tintOpacity: 0.14)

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
                        GlassSectionHeader(title: "获取与下载")

                        if book.links.isEmpty {
                            Text("当前书目未提供直链文件，可通过下方网页搜索引擎查找资源。")
                                .font(.system(size: 13, design: .rounded))
                                .foregroundStyle(.white.opacity(0.65))
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .liquidGlass(cornerRadius: 16)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(book.links) { link in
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
                                .liquidGlass(cornerRadius: 18)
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
                                            .liquidGlassCapsule(tint: .white, tintOpacity: 0.08)
                                        }
                                        .buttonStyle(LiquidGlassButtonStyle(haptic: .searchLaunch, scale: 0.95))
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
        .overlay(alignment: .bottom) {
            if let notice {
                Text(notice)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .liquidGlassCapsule(tint: .white, tintOpacity: 0.12)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 26)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(nanoseconds: 2_600_000_000)
                        withAnimation(.easeOut(duration: 0.25)) { self.notice = nil }
                    }
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: notice)
    }

    @ViewBuilder
    private func linkActionRow(_ link: BookDownloadLink) -> some View {
        let localBook = downloadManager.isDownloaded(bookTitle: book.title, format: link.format)
        let progress = downloadManager.progress(for: link.url)

        Button {
            if let localBook {
                readingBook = localBook
                return
            }
            guard progress == nil, !resolving else { return }

            if book.origin.isDirect {
                if !link.format.isDirectDownloadable {
                    let fallbackEngine = sourceStore.enabledWebEngines.first
                        ?? WebSearchEngineItem(name: book.sourceName, urlTemplate: link.url.absoluteString)
                    activeWebContext = WebLaunchContext(
                        engine: fallbackEngine,
                        query: book.title,
                        overrideURL: link.url
                    )
                } else {
                    downloadManager.startDownload(book: book, link: link)
                }
                return
            }

            // 原生书源：解析 → 直接落盘，不跳浏览器
            resolving = true
            Task {
                do {
                    let outcome = try await SourceRegistry.shared.beginDownload(book, manager: downloadManager)
                    switch outcome {
                    case .started(let note), .imported(let note):
                        notice = note
                    }
                    HapticEngine.shared.play(.downloadComplete)
                } catch {
                    notice = error.localizedDescription
                    HapticEngine.shared.play(.errorPulse)
                }
                resolving = false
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
                    if resolving {
                        Text("正在解析下载地址…")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    } else if !book.origin.isDirect {
                        Text(book.origin.isTextSource ? "合成 TXT 并存入书架" : "在 App 内直接下载")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    } else if !link.format.isDirectDownloadable {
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
                        Text("下载 \(link.format.badgeText) 到本地书架")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }

                    Text(link.url.host ?? link.url.absoluteString)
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
            .liquidGlass(cornerRadius: 16, tint: localBook != nil ? accent : .white, tintOpacity: localBook != nil ? 0.12 : 0.05)
        }
        .buttonStyle(LiquidGlassButtonStyle(haptic: link.format.isDirectDownloadable ? .downloadStart : .glassTap, scale: 0.98))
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
