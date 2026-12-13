import SwiftUI
import UIKit

// MARK: - 1. Live-Preview Floating Typography, Margins & Page-Turn Drawer

struct ReaderTypographyOverlay: View {
    @ObservedObject private var settings = ReaderSettingsStore.shared
    let onClose: () -> Void

    @State private var showFontPicker = false
    @State private var fontStatusToast: String?
    @State private var customBgColor: Color = .black
    @State private var customTextColor: Color = .white

    private var accent: Color { settings.effectiveAccentColor }

    var body: some View {
        VStack(spacing: 0) {
            // Transparent top region: tap anywhere above the drawer to dismiss while watching live preview
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    HapticEngine.shared.play(.softTick)
                    onClose()
                }

            VStack(spacing: 0) {
                HStack {
                    Capsule()
                        .fill(Color.white.opacity(0.32))
                        .frame(width: 36, height: 4)
                }
                .padding(.top, 8)
                .padding(.bottom, 6)

                HStack {
                    Text("排版 · 边距 · 翻页")
                        .font(.system(size: 16, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("完成") {
                        HapticEngine.shared.play(.glassTap)
                        onClose()
                    }
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        // 1. Page Turn Style (4 Apple Books modes)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("翻页方式")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.6))

                            HStack(spacing: 8) {
                                ForEach(ReaderPageTurnStyle.allCases) { style in
                                    let active = settings.pageTurnStyle == style
                                    Button {
                                        HapticEngine.shared.play(.pillSwitch)
                                        settings.pageTurnStyle = style
                                    } label: {
                                        VStack(spacing: 4) {
                                            Image(systemName: style.iconName)
                                                .font(.system(size: 13, weight: .semibold))
                                            Text(style.displayName)
                                                .font(.system(size: 10, weight: active ? .bold : .medium, design: .rounded))
                                        }
                                        .foregroundStyle(active ? .black : .white.opacity(0.84))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            active ? accent : Color.white.opacity(0.08),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        )
                                    }
                                    .buttonStyle(LiquidGlassButtonStyle(scale: 0.96))
                                }
                            }
                        }

                        // 2. Unrestricted Independent Top/Bottom/Left/Right Margins
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("四向页边距（支持任意数值输入或滑动）")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.6))
                                Spacer()
                                Button("重置默认") {
                                    HapticEngine.shared.play(.softTick)
                                    settings.resetMargins()
                                }
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(accent)
                            }

                            VStack(spacing: 10) {
                                marginControlRow(title: "上边距", value: $settings.marginTop)
                                marginControlRow(title: "下边距", value: $settings.marginBottom)
                                marginControlRow(title: "左边距", value: $settings.marginLeft)
                                marginControlRow(title: "右边距", value: $settings.marginRight)
                            }
                            .padding(12)
                            .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.055)
                        }

                        // 3. Eye-Care Theme Presets + Custom HEX
                        VStack(alignment: .leading, spacing: 8) {
                            Text("护眼配色预设")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.6))

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 9) {
                                    ForEach(ReaderTheme.allCases) { theme in
                                        let selected = settings.currentTheme == theme
                                        Button {
                                            HapticEngine.shared.play(.pillSwitch)
                                            settings.currentTheme = theme
                                        } label: {
                                            VStack(spacing: 5) {
                                                ZStack {
                                                    Circle()
                                                        .fill(theme == .custom ? settings.effectiveBackgroundColor : theme.backgroundColor)
                                                        .frame(width: 30, height: 30)
                                                        .overlay(
                                                            Circle().strokeBorder(
                                                                selected ? theme.accentColor : Color.white.opacity(0.32),
                                                                lineWidth: selected ? 2.4 : 1
                                                            )
                                                        )
                                                    if theme == .custom {
                                                        Image(systemName: "eyedropper")
                                                            .font(.system(size: 11, weight: .semibold))
                                                            .foregroundStyle(settings.effectiveTextColor)
                                                    }
                                                }
                                                Text(theme.displayName)
                                                    .font(.system(size: 10, weight: selected ? .bold : .medium, design: .rounded))
                                                    .foregroundStyle(selected ? .white : .white.opacity(0.68))
                                            }
                                            .frame(width: 62)
                                            .padding(.vertical, 8)
                                            .liquidGlassCard(
                                                cornerRadius: 14,
                                                tint: selected ? theme.accentColor : .white,
                                                tintOpacity: selected ? 0.14 : 0.04
                                            )
                                        }
                                        .buttonStyle(LiquidGlassButtonStyle(scale: 0.95))
                                    }
                                }
                            }

                            if settings.currentTheme == .custom {
                                VStack(spacing: 8) {
                                    HStack(spacing: 12) {
                                        ColorPicker("背景色", selection: $customBgColor, supportsOpacity: false)
                                            .foregroundStyle(.white)
                                            .font(.system(size: 12, design: .rounded))
                                            .onChange(of: customBgColor) { newColor in
                                                settings.customBgHex = newColor.hexString
                                            }
                                        TextField("#10131C", text: $settings.customBgHex)
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundStyle(.white)
                                            .frame(width: 84)
                                            .padding(6)
                                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                    }
                                    HStack(spacing: 12) {
                                        ColorPicker("文字色", selection: $customTextColor, supportsOpacity: false)
                                            .foregroundStyle(.white)
                                            .font(.system(size: 12, design: .rounded))
                                            .onChange(of: customTextColor) { newColor in
                                                settings.customTextHex = newColor.hexString
                                            }
                                        TextField("#E5E7EB", text: $settings.customTextHex)
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundStyle(.white)
                                            .frame(width: 84)
                                            .padding(6)
                                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                    }
                                }
                                .padding(10)
                                .liquidGlassCard(cornerRadius: 14, tintOpacity: 0.06)
                            }
                        }

                        // 4. Font Family + Custom TTF/OTF Import
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("字体族")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.6))
                                Spacer()
                                Button {
                                    HapticEngine.shared.play(.glassTap)
                                    showFontPicker = true
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "plus.circle")
                                        Text(settings.customFontFileName.isEmpty ? "导入 .ttf / .otf" : settings.customFontFileName)
                                            .lineLimit(1)
                                    }
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(accent)
                                }
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(ReaderFontFamily.allCases) { family in
                                        let disabledCustom = family == .custom && settings.customFontURL == nil
                                        let active = settings.fontFamily == family
                                        Button {
                                            if disabledCustom {
                                                showFontPicker = true
                                            } else {
                                                HapticEngine.shared.play(.pillSwitch)
                                                settings.fontFamily = family
                                            }
                                        } label: {
                                            Text(family.displayName)
                                                .font(.system(size: 12, weight: active ? .bold : .medium, design: .rounded))
                                                .foregroundStyle(active ? .black : .white.opacity(disabledCustom ? 0.45 : 0.85))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(
                                                    active ? accent : Color.white.opacity(0.08),
                                                    in: Capsule()
                                                )
                                        }
                                        .buttonStyle(LiquidGlassButtonStyle(scale: 0.95))
                                    }
                                }
                            }

                            if let fontStatusToast {
                                Text(fontStatusToast)
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundStyle(accent)
                            }
                        }

                        // 5. Fine Typography Controls
                        VStack(spacing: 12) {
                            sliderRow(title: "字号", valueLabel: "\(Int(settings.fontSize)) pt") {
                                Slider(value: $settings.fontSize, in: 12...36, step: 1).tint(accent)
                            }
                            sliderRow(title: "字重", valueLabel: weightName(settings.fontWeight)) {
                                HStack(spacing: 6) {
                                    ForEach([300, 400, 500, 600], id: \.self) { w in
                                        let active = settings.fontWeight == w
                                        Button {
                                            HapticEngine.shared.play(.softTick)
                                            settings.fontWeight = w
                                        } label: {
                                            Text(weightName(w))
                                                .font(.system(size: 11, weight: active ? .bold : .medium, design: .rounded))
                                                .foregroundStyle(active ? .black : .white.opacity(0.8))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 6)
                                                .background(active ? accent : Color.white.opacity(0.08), in: Capsule())
                                        }
                                    }
                                }
                            }
                            sliderRow(title: "行距", valueLabel: String(format: "%.2f", settings.lineHeight)) {
                                Slider(value: $settings.lineHeight, in: 1.2...2.6, step: 0.05).tint(accent)
                            }
                            sliderRow(title: "段间距", valueLabel: "\(Int(settings.paragraphSpacing)) pt") {
                                Slider(value: $settings.paragraphSpacing, in: 0...40, step: 2).tint(accent)
                            }
                            sliderRow(title: "字间距", valueLabel: String(format: "%.1f pt", settings.letterSpacing)) {
                                Slider(value: $settings.letterSpacing, in: 0...4.0, step: 0.2).tint(accent)
                            }
                            sliderRow(title: "首行缩进", valueLabel: String(format: "%.1f 字符", settings.firstLineIndent)) {
                                Slider(value: $settings.firstLineIndent, in: 0...4.0, step: 0.5).tint(accent)
                            }
                            Toggle("两端对齐排版", isOn: $settings.justifyText)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .tint(accent)
                            Toggle("显示页眉章节名与页码", isOn: $settings.showStatusFooter)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .tint(accent)
                        }
                        .padding(14)
                        .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.055)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 26)
                }
            }
            .frame(maxHeight: UIScreen.main.bounds.height * 0.54)
            .background {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color(red: 0.055, green: 0.068, blue: 0.115).opacity(0.94))
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.9)
                    )
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .onAppear {
            customBgColor = Color(hexString: settings.customBgHex) ?? Color(red: 0.06, green: 0.07, blue: 0.11)
            customTextColor = Color(hexString: settings.customTextHex) ?? .white
        }
        .sheet(isPresented: $showFontPicker) {
            DocumentPickerSheet { urls in
                showFontPicker = false
                guard let first = urls.first else { return }
                if settings.importCustomFont(from: first) {
                    fontStatusToast = "已加载字体：\(first.lastPathComponent)"
                    HapticEngine.shared.play(.downloadComplete)
                } else {
                    fontStatusToast = "请选择 .ttf 或 .otf 字体文件"
                    HapticEngine.shared.play(.errorPulse)
                }
            }
        }
    }

    private func marginControlRow(title: String, value: Binding<Double>) -> some View {
        let sliderBinding = Binding<Double>(
            get: { min(max(value.wrappedValue, 0), 120) },
            set: { value.wrappedValue = $0 }
        )

        return HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.82))
                .frame(width: 44, alignment: .leading)

            Slider(value: sliderBinding, in: 0...120, step: 1)
                .tint(accent)

            Button {
                HapticEngine.shared.play(.softTick)
                value.wrappedValue = max(0, value.wrappedValue - 2)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.1), in: Circle())
            }

            TextField("0", value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(accent)
                .frame(width: 46, height: 26)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

            Button {
                HapticEngine.shared.play(.softTick)
                value.wrappedValue = value.wrappedValue + 2
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.1), in: Circle())
            }
        }
    }

    private func weightName(_ w: Int) -> String {
        switch w {
        case 300: return "细体"
        case 400: return "常规"
        case 500: return "中等"
        default: return "半粗"
        }
    }

    private func sliderRow<Control: View>(title: String, valueLabel: String, @ViewBuilder control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(valueLabel)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
            }
            control()
        }
    }
}

// MARK: - 2. Full-Book Instant Search Sheet

struct ReaderSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = ReaderSettingsStore.shared

    let bookTitle: String
    let runSearch: (String) async -> [BookSearchHit]
    let onSelectHit: (BookSearchHit) -> Void

    @State private var query: String = ""
    @State private var hits: [BookSearchHit] = []
    @State private var isSearching: Bool = false

    private var accent: Color { settings.effectiveAccentColor }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 14) {
                HStack {
                    Text("全书检索 · \(bookTitle)")
                        .font(.system(size: 16, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Button("关闭") { dismiss() }
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                }
                .padding(.top, 18)

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.white.opacity(0.5))
                    TextField("输入全书关键词...", text: $query)
                        .foregroundStyle(.white)
                        .tint(accent)
                        .submitLabel(.search)
                        .onSubmit { trigger() }
                    Button("搜索") { trigger() }
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(accent, in: Capsule())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .liquidGlassCapsule(tintOpacity: 0.08)

                if isSearching {
                    Spacer()
                    ProgressView().tint(accent)
                    Spacer()
                } else if hits.isEmpty {
                    Spacer()
                    Text(query.isEmpty ? "输入人物名、关键句或地名，瞬间定位全书章节。" : "未找到包含「\(query)」的片段。")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 10) {
                            ForEach(hits) { hit in
                                Button {
                                    HapticEngine.shared.play(.pillSwitch)
                                    onSelectHit(hit)
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(hit.chapterTitle)
                                            .font(.system(size: 12, weight: .bold, design: .rounded))
                                            .foregroundStyle(accent)
                                        Text("...\(hit.snippet)...")
                                            .font(.system(size: 13, design: .serif))
                                            .foregroundStyle(.white.opacity(0.88))
                                            .lineLimit(3)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                                    .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.05)
                                }
                                .buttonStyle(LiquidGlassButtonStyle(scale: 0.98))
                            }
                        }
                        .padding(.bottom, 24)
                    }
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private func trigger() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        HapticEngine.shared.play(.searchLaunch)
        isSearching = true
        Task {
            let found = await runSearch(q)
            hits = found
            isSearching = false
        }
    }
}

// MARK: - 3. Unified TOC / Bookmarks / Notes + Markdown Export Sheet

struct ReaderDrawerChapter: Identifiable {
    let id: Int
    let title: String
    let fragment: String?
}

struct ReaderNotesAndBookmarksSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var annotationStore = AnnotationStore.shared
    @ObservedObject private var settings = ReaderSettingsStore.shared

    let book: DownloadedBook
    let chapters: [ReaderDrawerChapter]
    let currentChapterIndex: Int
    let onSelectChapter: (Int, String?) -> Void
    let onSelectBookmark: (ReaderBookmark) -> Void
    let onSelectAnnotation: (ReaderAnnotation) -> Void

    enum TabSection: String, CaseIterable {
        case toc = "目录"
        case bookmarks = "书签"
        case notes = "笔记"
    }

    @State private var activeSection: TabSection = .toc
    @State private var exportMarkdownURL: URL?

    private var accent: Color { settings.effectiveAccentColor }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 14) {
                HStack {
                    Text(book.title)
                        .font(.system(size: 16, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        let md = annotationStore.exportMarkdown(for: book)
                        let fileName = "\(book.title)_笔记.md".replacingOccurrences(of: "/", with: "_")
                        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
                        if (try? Data(md.utf8).write(to: tmp, options: .atomic)) != nil {
                            exportMarkdownURL = tmp
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.arrow.up")
                            Text("导出 MD")
                        }
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(accent, in: Capsule())
                    }
                    Button("关闭") { dismiss() }
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.leading, 8)
                }
                .padding(.top, 18)

                Picker("", selection: $activeSection) {
                    ForEach(TabSection.allCases, id: \.self) { sec in
                        Text(sec.rawValue).tag(sec)
                    }
                }
                .pickerStyle(.segmented)

                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 8) {
                        switch activeSection {
                        case .toc:
                            ForEach(chapters) { chap in
                                let isCur = chap.id == currentChapterIndex
                                Button {
                                    HapticEngine.shared.play(.pillSwitch)
                                    onSelectChapter(chap.id, chap.fragment)
                                    dismiss()
                                } label: {
                                    HStack {
                                        Circle()
                                            .fill(isCur ? accent : Color.white.opacity(0.22))
                                            .frame(width: 7, height: 7)
                                        Text(chap.title)
                                            .font(.system(size: 14, weight: isCur ? .bold : .medium, design: .serif))
                                            .foregroundStyle(isCur ? accent : .white.opacity(0.88))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                        Text("第 \(chap.id + 1) 节")
                                            .font(.system(size: 11, design: .rounded))
                                            .foregroundStyle(.white.opacity(0.45))
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .liquidGlassCard(cornerRadius: 14, tint: isCur ? accent : .white, tintOpacity: isCur ? 0.14 : 0.04)
                                }
                            }

                        case .bookmarks:
                            let bms = annotationStore.bookmarks(for: book.id)
                            if bms.isEmpty {
                                emptyNoteHint("暂无书签，阅读时点击右上角书签图标即可添加。")
                            } else {
                                ForEach(bms) { bm in
                                    HStack {
                                        Button {
                                            HapticEngine.shared.play(.pillSwitch)
                                            onSelectBookmark(bm)
                                            dismiss()
                                        } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(bm.chapterTitle)
                                                    .font(.system(size: 14, weight: .semibold, design: .serif))
                                                    .foregroundStyle(accent)
                                                if !bm.excerpt.isEmpty {
                                                    Text(bm.excerpt)
                                                        .font(.system(size: 12, design: .rounded))
                                                        .foregroundStyle(.white.opacity(0.75))
                                                        .lineLimit(2)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        Button(role: .destructive) {
                                            annotationStore.deleteBookmark(bm)
                                        } label: {
                                            Image(systemName: "trash")
                                                .foregroundStyle(.white.opacity(0.45))
                                        }
                                    }
                                    .padding(14)
                                    .liquidGlassCard(cornerRadius: 14, tintOpacity: 0.05)
                                }
                            }

                        case .notes:
                            let anns = annotationStore.annotations(for: book.id)
                            if anns.isEmpty {
                                emptyNoteHint("长按选中正文即可高亮划线、添加笔记或查词典。")
                            } else {
                                ForEach(anns) { ann in
                                    HStack(alignment: .top, spacing: 10) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color(hexString: ann.colorHex) ?? .yellow)
                                            .frame(width: 4)
                                        Button {
                                            HapticEngine.shared.play(.pillSwitch)
                                            onSelectAnnotation(ann)
                                            dismiss()
                                        } label: {
                                            VStack(alignment: .leading, spacing: 5) {
                                                Text(ann.chapterTitle)
                                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                                    .foregroundStyle(accent)
                                                Text(ann.quote)
                                                    .font(.system(size: 13, design: .serif))
                                                    .foregroundStyle(.white.opacity(0.9))
                                                    .lineLimit(3)
                                                    .multilineTextAlignment(.leading)
                                                if !ann.note.isEmpty {
                                                    Text("笔记：\(ann.note)")
                                                        .font(.system(size: 12, design: .rounded))
                                                        .foregroundStyle(.white.opacity(0.7))
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        Button(role: .destructive) {
                                            annotationStore.deleteAnnotation(ann)
                                        } label: {
                                            Image(systemName: "trash")
                                                .foregroundStyle(.white.opacity(0.45))
                                        }
                                    }
                                    .padding(14)
                                    .liquidGlassCard(cornerRadius: 14, tintOpacity: 0.05)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
            .padding(.horizontal, 18)
        }
        .onAppear {
            annotationStore.loadForBook(book.id)
        }
        .sheet(isPresented: Binding(
            get: { exportMarkdownURL != nil },
            set: { if !$0 { exportMarkdownURL = nil } }
        )) {
            if let exportMarkdownURL {
                ActivityShareSheet(items: [exportMarkdownURL])
            }
        }
    }

    private func emptyNoteHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, design: .rounded))
            .foregroundStyle(.white.opacity(0.55))
            .multilineTextAlignment(.center)
            .padding(.vertical, 44)
    }
}

// MARK: - 4. TTS Control Panel

struct TTSControlPanel: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var tts = TTSManager.shared
    @ObservedObject private var settings = ReaderSettingsStore.shared

    let onStartIfNeeded: () -> Void

    private var accent: Color { settings.effectiveAccentColor }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("沉浸听书 (TTS)")
                        .font(.system(size: 17, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("收起") { dismiss() }
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                }
                .padding(.top, 18)

                // Live sentence display
                VStack(alignment: .leading, spacing: 6) {
                    Text(tts.isSpeaking ? "正在朗读 (\(tts.currentSentenceIndex + 1)/\(max(tts.totalSentences, 1)))" : "准备就绪")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                    Text(tts.currentSentence.isEmpty ? "点击下方播放按钮，支持锁屏后台连续听书并自动翻章。" : tts.currentSentence)
                        .font(.system(size: 14, design: .serif))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.06)

                // Transport buttons
                HStack(spacing: 18) {
                    Button {
                        tts.previousSentence()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .liquidGlassCapsule(tintOpacity: 0.08)
                    }
                    .disabled(!tts.isSpeaking)

                    Button {
                        if tts.isSpeaking {
                            tts.pauseOrResume()
                        } else {
                            onStartIfNeeded()
                        }
                    } label: {
                        Image(systemName: tts.isSpeaking && !tts.isPaused ? "pause.fill" : "play.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(.black)
                            .frame(width: 60, height: 60)
                            .background(accent, in: Circle())
                    }

                    Button {
                        tts.nextSentence()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .liquidGlassCapsule(tintOpacity: 0.08)
                    }
                    .disabled(!tts.isSpeaking)

                    if tts.isSpeaking {
                        Button {
                            tts.stop()
                            HapticEngine.shared.play(.softTick)
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(.red.opacity(0.85))
                                .frame(width: 46, height: 46)
                                .liquidGlassCapsule(tintOpacity: 0.08)
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                // Speed & Voice
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("语速")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                        Spacer()
                        Text(String(format: "%.2fx", tts.speedMultiplier))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(accent)
                    }
                    Slider(
                        value: Binding(
                            get: { tts.speedMultiplier },
                            set: { tts.updateSpeed($0) }
                        ),
                        in: 0.75...2.0,
                        step: 0.05
                    )
                    .tint(accent)

                    let voices = tts.availableChineseVoices()
                    if !voices.isEmpty {
                        Text("音色选择")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(voices, id: \.identifier) { voice in
                                    let active = tts.selectedVoiceIdentifier == voice.identifier
                                    Button {
                                        tts.selectedVoiceIdentifier = voice.identifier
                                        HapticEngine.shared.play(.pillSwitch)
                                        if tts.isSpeaking { tts.updateSpeed(tts.speedMultiplier) }
                                    } label: {
                                        Text(voice.name)
                                            .font(.system(size: 11, weight: active ? .bold : .medium, design: .rounded))
                                            .foregroundStyle(active ? .black : .white.opacity(0.85))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(active ? accent : Color.white.opacity(0.08), in: Capsule())
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.05)

                // Sleep timer
                HStack(spacing: 8) {
                    Text("定时")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.68))
                    ForEach([15, 30, 60], id: \.self) { mins in
                        let active = tts.sleepMinutesRemaining == mins
                        Button("\(mins)分") {
                            tts.setSleepTimer(minutes: active ? nil : mins)
                            HapticEngine.shared.play(.pillSwitch)
                        }
                        .font(.system(size: 11, weight: active ? .bold : .medium, design: .rounded))
                        .foregroundStyle(active ? .black : .white.opacity(0.8))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(active ? accent : Color.white.opacity(0.08), in: Capsule())
                    }
                    Button("本章后停") {
                        tts.setStopAfterChapter()
                        HapticEngine.shared.play(.pillSwitch)
                    }
                    .font(.system(size: 11, weight: tts.isStopAfterChapterEnabled ? .bold : .medium, design: .rounded))
                    .foregroundStyle(tts.isStopAfterChapterEnabled ? .black : .white.opacity(0.8))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(tts.isStopAfterChapterEnabled ? accent : Color.white.opacity(0.08), in: Capsule())
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 18)
        }
        .presentationDetents([.height(470)])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 5. Native Dictionary Lookup & Note Editor

struct DictionaryLookupSheet: UIViewControllerRepresentable {
    let term: String

    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }

    func updateUIViewController(_ uiViewController: UIReferenceLibraryViewController, context: Context) {}
}

struct NoteEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = ReaderSettingsStore.shared

    let quote: String
    @State var noteText: String
    let onSave: (String) -> Void

    private var accent: Color { settings.effectiveAccentColor }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button("取消") { dismiss() }
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text("添加批注笔记")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("保存") {
                        onSave(noteText)
                        HapticEngine.shared.play(.downloadComplete)
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                }
                .padding(.top, 18)

                Text(quote)
                    .font(.system(size: 13, design: .serif))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(3)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .liquidGlassCard(cornerRadius: 14, tintOpacity: 0.05)

                TextEditor(text: $noteText)
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(.white)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.06)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 22)
        }
        .presentationDetents([.medium])
    }
}
