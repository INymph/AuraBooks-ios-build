import SwiftUI

struct ExploreSearchView: View {
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var downloadManager: DownloadManager
    @ObservedObject var searchService: BookSearchService

    @Binding var selectedTab: AuraTab

    @State private var query: String = ""
    @State private var selectedSourceFilter: String = "全部"
    @State private var selectedBook: BookItem?
    @State private var activeWebEngine: WebSearchEngineItem?
    @State private var showAddWebEngine: Bool = false
    @FocusState private var searchFocused: Bool

    private var accent: Color {
        sourceStore.currentTheme.primaryColor
    }

    private var availableSources: [String] {
        var names = ["全部"]
        let distinct = Set(searchService.results.map { $0.sourceName })
        names.append(contentsOf: distinct.sorted())
        return names
    }

    private var filteredResults: [BookItem] {
        guard selectedSourceFilter != "全部" else { return searchService.results }
        return searchService.results.filter { $0.sourceName == selectedSourceFilter }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                headerSection
                searchBarSection
                webSearchStripSection
                nativeResultsSection
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if query.isEmpty && !searchService.activeQuery.isEmpty {
                query = searchService.activeQuery
            }
        }
        .task {
            await searchService.loadFeaturedIfNeeded(store: sourceStore)
        }
        .sheet(item: $selectedBook) { book in
            BookDetailSheet(book: book)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
        .sheet(item: $activeWebEngine) { engine in
            GlassWebSearchSheet(initialEngine: engine, query: query)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showAddWebEngine) {
            EditWebEngineSheet(existing: nil) { newItem in
                sourceStore.upsertWebEngine(newItem)
                HapticEngine.shared.play(.downloadComplete)
            }
        }
    }

    // MARK: - Editorial Header

    private var headerSection: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("AuraBooks")
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                Text(searchService.activeQuery.isEmpty ? "中文开放书库 · 网页聚合与极简液态玻璃阅读" : "正在检索「\(searchService.activeQuery)」")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            Button {
                HapticEngine.shared.play(.glassTap)
                selectedTab = .studio
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 38, height: 38)
                    .liquidGlassCapsule(tint: accent, tintOpacity: 0.1)
            }
            .buttonStyle(LiquidGlassButtonStyle(scale: 0.92))
        }
    }

    // MARK: - Floating Liquid Glass Search Bar

    private var searchBarSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(searchFocused ? accent : .white.opacity(0.55))

            TextField("搜索中文小说、古典名著或作者...", text: $query)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .tint(accent)
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit {
                    triggerSearch()
                }

            if !query.isEmpty {
                Button {
                    HapticEngine.shared.play(.softTick)
                    query = ""
                    selectedSourceFilter = "全部"
                    Task {
                        await searchService.search(query: "", store: sourceStore)
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.9))
            }

            Button {
                triggerSearch()
            } label: {
                Text("搜索")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(accent, in: Capsule())
            }
            .buttonStyle(LiquidGlassButtonStyle(scale: 0.94))
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .liquidGlassCapsule(
            tint: searchFocused ? accent : .white,
            tintOpacity: searchFocused ? 0.12 : 0.07,
            borderOpacity: searchFocused ? 0.55 : 0.36
        )
        .animation(.easeInOut(duration: 0.2), value: searchFocused)
    }

    // MARK: - Web Search Engine Quick Strip

    private var webSearchStripSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassSectionHeader(
                title: "网页检索直达",
                trailing: query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "点击直达网站" : "带入关键词检索"
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(sourceStore.enabledPinnedWebEngines) { engine in
                        Button {
                            HapticEngine.shared.play(.searchLaunch)
                            searchFocused = false
                            activeWebEngine = engine
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: engine.iconSystemName)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(accent)
                                Text(engine.name)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.45))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .liquidGlassCard(cornerRadius: 20, tint: .white, tintOpacity: 0.07, borderOpacity: 0.34)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(scale: 0.95))
                    }

                    Button {
                        HapticEngine.shared.play(.glassTap)
                        showAddWebEngine = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                            Text("添加网页源")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(accent)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)
                        .liquidGlassCard(cornerRadius: 20, tint: accent, tintOpacity: 0.12, borderOpacity: 0.45)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(scale: 0.95))
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Native Open API & OPDS Results

    private var nativeResultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                GlassSectionHeader(
                    title: searchService.activeQuery.isEmpty ? "中文与公版名著精选" : "开放书库结果",
                    trailing: searchService.isSearching ? "检索中..." : "\(filteredResults.count) 本"
                )
            }

            if availableSources.count > 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(availableSources, id: \.self) { src in
                            let selected = selectedSourceFilter == src
                            Button {
                                HapticEngine.shared.play(.pillSwitch)
                                selectedSourceFilter = src
                            } label: {
                                Text(src)
                                    .font(.system(size: 12, weight: selected ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(selected ? accent : .white.opacity(0.68))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .liquidGlassCard(
                                        cornerRadius: 16,
                                        tint: selected ? accent : .white,
                                        tintOpacity: selected ? 0.14 : 0.04,
                                        borderOpacity: selected ? 0.48 : 0.22
                                    )
                            }
                            .buttonStyle(LiquidGlassButtonStyle(scale: 0.95))
                        }
                    }
                }
            }

            if searchService.isSearching && searchService.results.isEmpty {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(accent)
                        .scaleEffect(1.1)
                    Text("正在聚合中文开放书库与 OPDS 目录...")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.62))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 44)
                .liquidGlassCard(cornerRadius: 22)
            } else if let errorMsg = searchService.lastError, filteredResults.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(accent.opacity(0.85))
                    Text(errorMsg)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 36)
                .liquidGlassCard(cornerRadius: 22)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(filteredResults) { book in
                        BookGlassRow(book: book, accent: accent) {
                            HapticEngine.shared.play(.glassTap)
                            selectedBook = book
                        }
                    }
                }
            }
        }
    }

    private func triggerSearch() {
        HapticEngine.shared.play(.searchLaunch)
        searchFocused = false
        selectedSourceFilter = "全部"
        Task {
            await searchService.search(query: query, store: sourceStore)
        }
    }
}

// MARK: - Minimalist Book Row Card (Sibling Buttons, No Nested Gesture Conflict)

private struct BookGlassRow: View {
    @EnvironmentObject private var downloadManager: DownloadManager
    let book: BookItem
    let accent: Color
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTap) {
                HStack(spacing: 14) {
                    BookCoverView(
                        title: book.title,
                        author: book.author,
                        coverURL: book.coverURL,
                        cornerRadius: 12
                    )
                    .frame(width: 66, height: 94)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(book.title)
                            .font(.system(size: 15, weight: .semibold, design: .serif))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(book.author)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)

                        Spacer(minLength: 2)

                        HStack(spacing: 6) {
                            Text(book.sourceName)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.76))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.09), in: Capsule())

                            if book.wikisourceTitle != nil {
                                Text("TXT全文")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(BookFormatKind.txt.badgeColor)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(BookFormatKind.txt.badgeColor.opacity(0.15), in: Capsule())
                            } else {
                                ForEach(Array(book.links.prefix(2))) { link in
                                    Text(link.format.badgeText)
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(link.format.badgeColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(link.format.badgeColor.opacity(0.15), in: Capsule())
                                }
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(LiquidGlassButtonStyle(scale: 0.985))

            quickActionIndicator
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 20, tint: .white, tintOpacity: 0.055)
    }

    @ViewBuilder
    private var quickActionIndicator: some View {
        if let wsTitle = book.wikisourceTitle {
            if downloadManager.isDownloaded(bookTitle: wsTitle, format: .txt) != nil {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(accent)
            } else if let progress = downloadManager.activeTasks["wikisource://\(wsTitle)"] {
                ProgressView(value: progress)
                    .progressViewStyle(.circular)
                    .tint(accent)
            } else {
                Button {
                    downloadManager.downloadWikisourceText(title: wsTitle, author: book.author)
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(accent)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.9))
            }
        } else if let primary = book.primaryDownloadLink {
            if downloadManager.isDownloaded(bookTitle: book.title, format: primary.format) != nil {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(accent)
            } else if let progress = downloadManager.progress(for: primary.url) {
                ProgressView(value: progress)
                    .progressViewStyle(.circular)
                    .tint(accent)
            } else {
                Button {
                    downloadManager.startDownload(book: book, link: primary)
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.9))
            }
        } else {
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
        }
    }
}
