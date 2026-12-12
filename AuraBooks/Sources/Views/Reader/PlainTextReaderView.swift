import SwiftUI

private struct TextChapterChunk: Identifiable, Equatable {
    let id: Int
    let title: String
    let paragraphs: [String]
}

struct PlainTextReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = ReaderSettingsStore.shared

    let book: DownloadedBook
    let isFB2: Bool

    @State private var chapters: [TextChapterChunk] = []
    @State private var currentChapterIndex: Int = 0
    @State private var isLoading: Bool = true
    @State private var loadError: String?

    @State private var showChrome: Bool = true
    @State private var showTOC: Bool = false
    @State private var showTypography: Bool = false
    @State private var showShare: Bool = false

    private var theme: ReaderTheme { settings.currentTheme }

    private var currentTitle: String {
        guard chapters.indices.contains(currentChapterIndex) else { return book.title }
        return chapters[currentChapterIndex].title
    }

    var body: some View {
        ZStack {
            theme.backgroundColor
                .ignoresSafeArea()

            if isLoading {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(theme.accentColor)
                        .scaleEffect(1.15)
                    Text("正在智能转码排版《\(book.title)》...")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textColor.opacity(0.75))
                }
            } else if let loadError {
                VStack(spacing: 16) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(theme.accentColor)
                    Text(loadError)
                        .font(.system(size: 14, design: .rounded))
                        .foregroundStyle(theme.textColor.opacity(0.8))
                    Button("关闭") { dismiss() }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .liquidGlassCapsule(tintOpacity: 0.08)
                }
            } else if chapters.indices.contains(currentChapterIndex) {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: true) {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            Color.clear
                                .frame(height: 1)
                                .id("chapter_top")

                            Text(chapters[currentChapterIndex].title)
                                .font(.system(
                                    size: settings.fontSize + 4,
                                    weight: .bold,
                                    design: settings.useSerif ? .serif : .rounded
                                ))
                                .foregroundStyle(theme.textColor)
                                .padding(.top, 74)
                                .padding(.bottom, 6)

                            ForEach(Array(chapters[currentChapterIndex].paragraphs.enumerated()), id: \.offset) { _, paragraph in
                                Text(paragraph)
                                    .font(.system(
                                        size: settings.fontSize,
                                        weight: .regular,
                                        design: settings.useSerif ? .serif : .rounded
                                    ))
                                    .lineSpacing(CGFloat(settings.fontSize * (settings.lineHeight - 1.0)))
                                    .foregroundStyle(theme.textColor.opacity(0.94))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            bottomInlinePager
                                .padding(.top, 20)
                                .padding(.bottom, 92)
                        }
                        .padding(.horizontal, 22)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showChrome.toggle()
                        }
                        HapticEngine.shared.play(.softTick)
                    }
                    .onChange(of: currentChapterIndex) { _ in
                        proxy.scrollTo("chapter_top", anchor: .top)
                    }
                }
            }

            if showChrome && !chapters.isEmpty {
                VStack {
                    ReaderTopGlassBar(
                        title: book.title,
                        subtitle: currentTitle,
                        isDark: theme.isDark,
                        accent: theme.accentColor,
                        showTOCButton: true,
                        showTypographyButton: true,
                        onClose: { dismiss() },
                        onTOC: { showTOC = true },
                        onTypography: { showTypography = true },
                        onShare: { showShare = true }
                    )
                    .padding(.horizontal, 14)
                    .padding(.top, 8)

                    Spacer()

                    bottomGlassBar
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .task {
            await loadTextBook()
        }
        .sheet(isPresented: $showTOC) {
            ZStack {
                LiquidAmbientBackground()
                VStack(spacing: 14) {
                    HStack {
                        Text("章节目录（\(chapters.count)）")
                            .font(.system(size: 17, weight: .bold, design: .serif))
                            .foregroundStyle(.white)
                        Spacer()
                        Button("关闭") { showTOC = false }
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(theme.accentColor)
                    }
                    .padding(.top, 18)
                    .padding(.horizontal, 18)

                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 8) {
                            ForEach(chapters) { chap in
                                let isCurrent = chap.id == currentChapterIndex
                                Button {
                                    HapticEngine.shared.play(.pillSwitch)
                                    selectChapter(chap.id)
                                    showTOC = false
                                } label: {
                                    HStack {
                                        Text(chap.title)
                                            .font(.system(size: 14, weight: isCurrent ? .bold : .medium, design: .serif))
                                            .foregroundStyle(isCurrent ? theme.accentColor : .white.opacity(0.88))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                        Text("\(chap.id + 1)/\(chapters.count)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.white.opacity(0.45))
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .liquidGlassCard(cornerRadius: 14, tint: isCurrent ? theme.accentColor : .white, tintOpacity: isCurrent ? 0.14 : 0.04)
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
        .sheet(isPresented: $showTypography) {
            ReaderTypographySheet()
        }
        .sheet(isPresented: $showShare) {
            ActivityShareSheet(items: [book.fileURL])
        }
    }

    private var bottomInlinePager: some View {
        HStack(spacing: 12) {
            if currentChapterIndex > 0 {
                Button {
                    HapticEngine.shared.play(.pillSwitch)
                    selectChapter(currentChapterIndex - 1)
                } label: {
                    Text("← 上一章")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.textColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(theme.textColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.96))
            }

            if currentChapterIndex + 1 < chapters.count {
                Button {
                    HapticEngine.shared.play(.pillSwitch)
                    selectChapter(currentChapterIndex + 1)
                } label: {
                    Text("下一章 →")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.accentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(theme.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(LiquidGlassButtonStyle(scale: 0.96))
            }
        }
    }

    private var bottomGlassBar: some View {
        let fg: Color = theme.isDark ? .white : Color(red: 0.12, green: 0.14, blue: 0.18)
        let total = max(chapters.count, 1)
        let pct = min(max(Int((Double(currentChapterIndex + 1) / Double(total) * 100.0).rounded()), 1), 100)

        return HStack(spacing: 12) {
            Button {
                HapticEngine.shared.play(.pillSwitch)
                selectChapter(currentChapterIndex - 1)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("上一章")
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(currentChapterIndex > 0 ? fg : fg.opacity(0.3))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .disabled(currentChapterIndex <= 0)
            .buttonStyle(LiquidGlassButtonStyle(scale: 0.94))

            Spacer()

            Text("第 \(currentChapterIndex + 1) / \(total) 章 · \(pct)%")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(fg.opacity(0.78))

            Spacer()

            Button {
                HapticEngine.shared.play(.pillSwitch)
                selectChapter(currentChapterIndex + 1)
            } label: {
                HStack(spacing: 4) {
                    Text("下一章")
                    Image(systemName: "chevron.right")
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(currentChapterIndex + 1 < total ? theme.accentColor : fg.opacity(0.3))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .disabled(currentChapterIndex + 1 >= total)
            .buttonStyle(LiquidGlassButtonStyle(scale: 0.94))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .liquidGlassCapsule(
            tint: theme.isDark ? .white : .black,
            tintOpacity: theme.isDark ? 0.09 : 0.04,
            borderOpacity: theme.isDark ? 0.36 : 0.18
        )
    }

    private func selectChapter(_ index: Int) {
        guard chapters.indices.contains(index) else { return }
        currentChapterIndex = index
        ReadingProgressStore.shared.updateProgress(
            bookId: book.id,
            chapterIndex: index,
            scrollRatio: 0.5,
            totalChapters: chapters.count,
            chapterTitle: chapters[index].title
        )
    }

    private func loadTextBook() async {
        let fileURL = book.fileURL
        let fb2 = isFB2
        let title = book.title

        let parsed = await Task.detached(priority: .userInitiated) { () -> [TextChapterChunk] in
            guard let data = try? Data(contentsOf: fileURL) else { return [] }
            let rawString = Self.decodeText(data: data)
            let normalized = fb2 ? Self.extractReadableFB2(rawString) : rawString
            return Self.splitIntoChapters(normalized, bookTitle: title)
        }.value

        isLoading = false
        if parsed.isEmpty {
            loadError = "无法读取或解码该文本文件。"
            HapticEngine.shared.play(.errorPulse)
            return
        }

        chapters = parsed
        if let saved = ReadingProgressStore.shared.progress(for: book.id),
           parsed.indices.contains(saved.chapterIndex) {
            currentChapterIndex = saved.chapterIndex
        } else {
            ReadingProgressStore.shared.updateProgress(
                bookId: book.id,
                chapterIndex: 0,
                scrollRatio: 0.1,
                totalChapters: parsed.count,
                chapterTitle: parsed[0].title
            )
        }
    }

    // MARK: - Nonisolated Decoding & Chapter Splitting

    private nonisolated static func decodeText(data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        let gb18030 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        if let gb = String(data: data, encoding: gb18030) {
            return gb
        }
        if let utf16 = String(data: data, encoding: .utf16) {
            return utf16
        }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    private nonisolated static func extractReadableFB2(_ xml: String) -> String {
        var text = xml
        text = text.replacingOccurrences(of: "<binary[^>]*>.*?</binary>", with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</p>", with: "\n\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "</title>", with: "\n\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "<empty-line[^>]*/>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return text
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
    }

    private nonisolated static func splitIntoChapters(_ raw: String, bookTitle: String) -> [TextChapterChunk] {
        let cleaned = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else { return [] }

        let pattern = "(?m)^\\s*(第[零一二三四五六七八九十百千万0-9〇两]+[章节回卷集部篇][^\\n]{0,40}|Chapter\\s+\\d+[^\\n]{0,40})\\s*$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return chunkText(cleaned, baseTitle: bookTitle, startIndex: 0)
        }

        let nsText = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else {
            return chunkText(cleaned, baseTitle: bookTitle, startIndex: 0)
        }

        var result: [TextChapterChunk] = []

        let firstLoc = matches[0].range.location
        if firstLoc > 0 {
            let preface = nsText.substring(to: firstLoc).trimmingCharacters(in: .whitespacesAndNewlines)
            if !preface.isEmpty {
                result.append(contentsOf: chunkText(preface, baseTitle: "序言 / 前文", startIndex: result.count))
            }
        }

        for i in 0..<matches.count {
            let matchRange = matches[i].range
            let title = nsText.substring(with: matchRange).trimmingCharacters(in: .whitespacesAndNewlines)
            let bodyStart = matchRange.location + matchRange.length
            let bodyEnd = (i + 1 < matches.count) ? matches[i + 1].range.location : nsText.length
            let bodyLen = max(0, bodyEnd - bodyStart)
            let body = nsText.substring(with: NSRange(location: bodyStart, length: bodyLen))
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if body.count > 18_000 {
                result.append(contentsOf: chunkText(body, baseTitle: title, startIndex: result.count))
            } else {
                result.append(TextChapterChunk(id: result.count, title: title, paragraphs: toParagraphs(body)))
            }
        }

        return result
    }

    private nonisolated static func chunkText(_ text: String, baseTitle: String, startIndex: Int) -> [TextChapterChunk] {
        let maxChars = 10_000
        if text.count <= maxChars {
            return [TextChapterChunk(id: startIndex, title: baseTitle, paragraphs: toParagraphs(text))]
        }

        var chunks: [TextChapterChunk] = []
        var currentStart = text.startIndex
        var part = 1

        while currentStart < text.endIndex {
            let remaining = text.distance(from: currentStart, to: text.endIndex)
            if remaining <= maxChars {
                let slice = String(text[currentStart..<text.endIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !slice.isEmpty {
                    let label = part == 1 ? baseTitle : "\(baseTitle)（\(part)）"
                    chunks.append(TextChapterChunk(id: startIndex + chunks.count, title: label, paragraphs: toParagraphs(slice)))
                }
                break
            }

            let approxEnd = text.index(currentStart, offsetBy: maxChars)
            let newlineBreak = text[currentStart..<approxEnd].lastIndex(of: "\n")
            let splitIndex = newlineBreak.map { text.index(after: $0) } ?? approxEnd

            let slice = String(text[currentStart..<splitIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !slice.isEmpty {
                let label = "\(baseTitle)（\(part)）"
                chunks.append(TextChapterChunk(id: startIndex + chunks.count, title: label, paragraphs: toParagraphs(slice)))
                part += 1
            }
            currentStart = splitIndex
        }
        return chunks
    }

    private nonisolated static func toParagraphs(_ body: String) -> [String] {
        body
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
