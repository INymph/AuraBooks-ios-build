import SwiftUI

struct ExploreSearchView: View {
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var downloadManager: DownloadManager
    @StateObject private var searchService = BookSearchService()

    @Binding var selectedTab: AuraTab

    @State private var query: String = ""
    @State private var selectedSource: String? = nil
    @State private var selectedBook: BookItem?
    @State private var showSourceErrors: Bool = false
    @FocusState private var searchFocused: Bool

    private var accent: Color {
        sourceStore.currentTheme.primaryColor
    }

    private var visibleResults: [BookItem] {
        searchService.items(from: selectedSource)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 18) {
                headerSection
                searchBarSection
                sourceStripSection
                if !searchService.sourceErrors.isEmpty {
                    errorBanner
                }
                resultsSection
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 118)
        }
        .scrollDismissesKeyboard(.interactively)
        .task {
            await searchService.loadFeaturedIfNeeded(store: sourceStore)
        }
        .sheet(item: $selectedBook) { book in
            BookDetailSheet(book: book)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("AuraBooks")
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                Text(searchService.activeQuery.isEmpty
                     ? "聚合检索 · 一次问遍全部书源"
                     : "正在聚合检索「\(searchService.activeQuery)」")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer()
            Button {
                selectedTab = .studio
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 38, height: 38)
                    .liquidGlassCapsule(tint: accent, tintOpacity: 0.1)
            }
            .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.92))
        }
    }

    // MARK: - Search Bar

    private var searchBarSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(searchFocused ? accent : .white.opacity(0.55))

            TextField("书名 / 作者 / ISBN / 关键词", text: $query)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .tint(accent)
                .submitLabel(.search)
                .focused($searchFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { triggerSearch() }

            if !query.isEmpty {
                Button {
                    query = ""
                    selectedSource = nil
                    Task { await searchService.search(query: "", store: sourceStore) }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.9))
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
            .buttonStyle(LiquidGlassButtonStyle(haptic: .searchLaunch, scale: 0.94))
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .liquidGlassCapsule(
            tint: searchFocused ? accent : .white,
            tintOpacity: searchFocused ? 0.12 : 0.07,
            borderOpacity: searchFocused ? 0.55 : 0.36
        )
    }

    // MARK: - 书源切换（永远可见，带每源命中数）

    private var sourceStripSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("书源")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                Spacer()
                if searchService.isSearching {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini).tint(accent)
                        Text("聚合中")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(accent)
                    }
                } else {
                    Text("\(searchService.results.count) 条结果")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.white.opacity(0.4))
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    sourceChip(name: "全部", count: searchService.results.count, nameFilter: nil)

                    ForEach(sourceChips, id: \.id) { chip in
                        sourceChip(name: chip.name, count: chip.count, nameFilter: chip.name, failed: chip.failed)
                    }

                    Button {
                        selectedTab = .studio
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text("管理")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .liquidGlassCapsule(tint: accent, tintOpacity: 0.12, borderOpacity: 0.42)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.95))
                }
                .padding(.vertical, 2)
            }
        }
    }

    private struct SourceChip: Hashable {
        let id: String
        let name: String
        let count: Int
        let failed: Bool
    }

    private var sourceChips: [SourceChip] {
        let counts = Dictionary(uniqueKeysWithValues: searchService.countsBySource.map { ($0.name, $0.count) })
        var out: [SourceChip] = searchService.report.map {
            SourceChip(id: $0.id, name: $0.name, count: $0.count, failed: $0.error != nil)
        }
        // 结果里出现、但报告里没有的源（首屏缓存等）
        for (name, count) in counts where !out.contains(where: { $0.name == name }) {
            out.append(SourceChip(id: "extra:\(name)", name: name, count: count, failed: false))
        }
        return out.sorted { lhs, rhs in
            if lhs.failed != rhs.failed { return !lhs.failed }
            return lhs.count > rhs.count
        }
    }

    private func sourceChip(name: String, count: Int, nameFilter: String?, failed: Bool = false) -> some View {
        let isSelected = selectedSource == nameFilter
        return Button {
            selectedSource = nameFilter
            HapticEngine.shared.play(.pillSwitch)
        } label: {
            HStack(spacing: 5) {
                if failed {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange.opacity(0.9))
                }
                Text(name)
                    .font(.system(size: 12, weight: isSelected ? .bold : .medium, design: .rounded))
                Text("\(count)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .opacity(0.75)
            }
            .foregroundStyle(isSelected ? accent : .white.opacity(0.7))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .liquidGlassCapsule(
                tint: isSelected ? accent : .white,
                tintOpacity: isSelected ? 0.16 : 0.05,
                borderOpacity: isSelected ? 0.5 : 0.22
            )
        }
        .buttonStyle(LiquidGlassButtonStyle(haptic: .pillSwitch, scale: 0.95))
    }

    // MARK: - 失败原因

    private var errorBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showSourceErrors.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle")
                        .font(.system(size: 11, weight: .semibold))
                    Text("\(searchService.sourceErrors.count) 个书源这次没返回")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    Spacer()
                    Image(systemName: showSourceErrors ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(.orange.opacity(0.85))
            }
            .buttonStyle(.plain)

            if showSourceErrors {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(searchService.sourceErrors, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .liquidGlass(cornerRadius: 16, tintOpacity: 0.04)
    }

    // MARK: - Results

    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            GlassSectionHeader(
                title: searchService.activeQuery.isEmpty ? "精选" : (selectedSource ?? "全部书源"),
                trailing: searchService.isSearching ? "检索中..." : "\(visibleResults.count) 本"
            )

            if searchService.isSearching && searchService.results.isEmpty {
                VStack(spacing: 14) {
                    ProgressView().tint(accent).scaleEffect(1.1)
                    Text("正在同时检索 \(max(searchService.report.count, 1)) 个书源...")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.62))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .liquidGlass(cornerRadius: 22)
            } else if visibleResults.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(accent.opacity(0.85))
                    Text(searchService.lastError ?? (selectedSource == nil
                         ? "没有结果。换个关键词，或到「书源」页补一个源。"
                         : "这个书源这次没有命中，点「全部」看其它源。"))
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 34)
                .liquidGlass(cornerRadius: 22)
            } else {
                ForEach(visibleResults) { book in
                    BookGlassRow(book: book, accent: accent) {
                        selectedBook = book
                    }
                }
            }
        }
    }

    private func triggerSearch() {
        searchFocused = false
        selectedSource = nil
        let text = query
        Task { await searchService.search(query: text, store: sourceStore) }
    }
}

// MARK: - 结果行

private struct BookGlassRow: View {
    @EnvironmentObject private var downloadManager: DownloadManager
    let book: BookItem
    let accent: Color
    let onTap: () -> Void

    var body: some View {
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
                            .foregroundStyle(.white.opacity(0.72))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.09), in: Capsule())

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

                Spacer(minLength: 4)
                quickActionIndicator
            }
            .padding(12)
            .liquidGlass(cornerRadius: 20, tint: .white, tintOpacity: 0.055)
        }
        .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.98))
    }

    @ViewBuilder
    private var quickActionIndicator: some View {
        if let primary = book.primaryDownloadLink {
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
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .downloadStart, scale: 0.9))
            }
        } else {
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
        }
    }
}
