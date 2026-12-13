import Foundation
import SwiftUI
import CoreText

// MARK: - Reader Theme Palette

enum ReaderTheme: String, CaseIterable, Identifiable {
    case oledBlack
    case obsidian
    case sepia
    case paper
    case sage
    case duskBlue
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .oledBlack: return "OLED纯黑"
        case .obsidian: return "曜石暗夜"
        case .sepia: return "羊皮暖纸"
        case .paper: return "纯净白昼"
        case .sage: return "松烟护眼"
        case .duskBlue: return "静谧暮蓝"
        case .custom: return "自定义"
        }
    }

    var isDark: Bool {
        switch self {
        case .oledBlack, .obsidian, .duskBlue: return true
        case .sepia, .paper, .sage, .custom: return false
        }
    }

    var backgroundColor: Color {
        Color(hexString: backgroundHex) ?? Color(red: 0.043, green: 0.055, blue: 0.090)
    }

    var textColor: Color {
        Color(hexString: textHex) ?? Color(red: 0.894, green: 0.910, blue: 0.949)
    }

    var accentColor: Color {
        Color(hexString: accentHex) ?? Color(red: 0.431, green: 0.906, blue: 0.976)
    }

    var backgroundHex: String {
        switch self {
        case .oledBlack: return "#000000"
        case .obsidian: return "#0B0E17"
        case .sepia: return "#F4ECD8"
        case .paper: return "#FAFAFC"
        case .sage: return "#DCE8D6"
        case .duskBlue: return "#121C2B"
        case .custom: return "#10131C"
        }
    }

    var textHex: String {
        switch self {
        case .oledBlack: return "#D4D8E2"
        case .obsidian: return "#E4E8F2"
        case .sepia: return "#362B20"
        case .paper: return "#1A1D24"
        case .sage: return "#1F2E23"
        case .duskBlue: return "#D9E2EF"
        case .custom: return "#E5E7EB"
        }
    }

    var accentHex: String {
        switch self {
        case .oledBlack: return "#6EE7F9"
        case .obsidian: return "#6EE7F9"
        case .sepia: return "#8C5A2B"
        case .paper: return "#2563EB"
        case .sage: return "#2D6A4F"
        case .duskBlue: return "#7DD3FC"
        case .custom: return "#6EE7F9"
        }
    }
}

// MARK: - Typography Font Family & Reading Mode

enum ReaderFontFamily: String, CaseIterable, Identifiable {
    case songti
    case kaiti
    case fangsong
    case pingfang
    case rounded
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .songti: return "思源/华文宋体"
        case .kaiti: return "霞鹜/楷体"
        case .fangsong: return "仿宋雅韵"
        case .pingfang: return "现代黑体"
        case .rounded: return "柔和圆体"
        case .custom: return "导入字体"
        }
    }

    var cssFontStack: String {
        switch self {
        case .songti:
            return "'Songti SC', 'STSong', 'Noto Serif CJK SC', Georgia, serif"
        case .kaiti:
            return "'Kaiti SC', 'STKaiti', 'LXGW WenKai', Georgia, serif"
        case .fangsong:
            return "'STFangsong', 'FangSong', 'Songti SC', serif"
        case .pingfang:
            return "-apple-system, 'PingFang SC', 'Helvetica Neue', sans-serif"
        case .rounded:
            return "'Hiragino Maru Gothic ProN', ui-rounded, 'PingFang SC', sans-serif"
        case .custom:
            return "'AuraCustomFont', 'Songti SC', Georgia, serif"
        }
    }
}

enum ReaderPageTurnStyle: String, CaseIterable, Identifiable {
    case curl
    case slide
    case verticalScroll
    case none

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .curl: return "仿真翻页"
        case .slide: return "平移翻页"
        case .verticalScroll: return "上下滚动"
        case .none: return "无动画"
        }
    }

    var iconName: String {
        switch self {
        case .curl: return "book.pages.fill"
        case .slide: return "rectangle.portrait.on.rectangle.portrait"
        case .verticalScroll: return "scroll"
        case .none: return "bolt.fill"
        }
    }
}

// MARK: - Color HEX Helpers

extension Color {
    init?(hexString: String) {
        var hex = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }

    var isDarkLuminance: Bool {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let lum = 0.299 * r + 0.587 * g + 0.114 * b
        return lum < 0.5
    }
}

// MARK: - Publishing-Grade Reader Settings Store

@MainActor
final class ReaderSettingsStore: ObservableObject {
    static let shared = ReaderSettingsStore()

    @AppStorage("aura_reader_theme") var themeRaw: String = ReaderTheme.obsidian.rawValue
    @AppStorage("aura_reader_custom_bg_hex") var customBgHex: String = "#10131C"
    @AppStorage("aura_reader_custom_text_hex") var customTextHex: String = "#E5E7EB"

    @AppStorage("aura_reader_font_family") var fontFamilyRaw: String = ReaderFontFamily.songti.rawValue
    @AppStorage("aura_reader_custom_font_file") var customFontFileName: String = ""
    @AppStorage("aura_page_turn_style") var pageTurnStyleRaw: String = ReaderPageTurnStyle.curl.rawValue

    @AppStorage("aura_reader_font_size") var fontSize: Double = 19
    @AppStorage("aura_reader_font_weight") var fontWeight: Int = 400
    @AppStorage("aura_reader_line_height") var lineHeight: Double = 1.75
    @AppStorage("aura_reader_paragraph_spacing") var paragraphSpacing: Double = 12
    @AppStorage("aura_reader_letter_spacing") var letterSpacing: Double = 0.4
    @AppStorage("aura_reader_first_indent") var firstLineIndent: Double = 2.0
    @AppStorage("aura_margin_top") var marginTop: Double = 56
    @AppStorage("aura_margin_bottom") var marginBottom: Double = 44
    @AppStorage("aura_margin_left") var marginLeft: Double = 22
    @AppStorage("aura_margin_right") var marginRight: Double = 22
    @AppStorage("aura_reader_justify") var justifyText: Bool = true
    @AppStorage("aura_show_status_footer") var showStatusFooter: Bool = true

    private var registeredCustomFontName: String?
    private var registeredCustomFontPath: String = ""

    var currentTheme: ReaderTheme {
        get { ReaderTheme(rawValue: themeRaw) ?? .obsidian }
        set { themeRaw = newValue.rawValue }
    }

    var fontFamily: ReaderFontFamily {
        get { ReaderFontFamily(rawValue: fontFamilyRaw) ?? .songti }
        set { fontFamilyRaw = newValue.rawValue }
    }

    var pageTurnStyle: ReaderPageTurnStyle {
        get { ReaderPageTurnStyle(rawValue: pageTurnStyleRaw) ?? .curl }
        set { pageTurnStyleRaw = newValue.rawValue }
    }

    var effectiveBgHex: String {
        if currentTheme == .custom, Color(hexString: customBgHex) != nil {
            return customBgHex.hasPrefix("#") ? customBgHex : "#\(customBgHex)"
        }
        return currentTheme.backgroundHex
    }

    var effectiveTextHex: String {
        if currentTheme == .custom, Color(hexString: customTextHex) != nil {
            return customTextHex.hasPrefix("#") ? customTextHex : "#\(customTextHex)"
        }
        return currentTheme.textHex
    }

    var effectiveAccentHex: String {
        currentTheme.accentHex
    }

    var effectiveBackgroundColor: Color {
        Color(hexString: effectiveBgHex) ?? currentTheme.backgroundColor
    }

    var effectiveTextColor: Color {
        Color(hexString: effectiveTextHex) ?? currentTheme.textColor
    }

    var effectiveAccentColor: Color {
        currentTheme.accentColor
    }

    var effectiveIsDark: Bool {
        if currentTheme == .custom {
            return effectiveBackgroundColor.isDarkLuminance
        }
        return currentTheme.isDark
    }

    var effectiveUIBackgroundColor: UIColor {
        UIColor(effectiveBackgroundColor)
    }

    var customFontsDirectory: URL {
        DownloadManager.documentsDirectory.appendingPathComponent("CustomFonts", isDirectory: true)
    }

    var customFontURL: URL? {
        guard !customFontFileName.isEmpty else { return nil }
        let url = customFontsDirectory.appendingPathComponent(customFontFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var styleSignature: String {
        "\(themeRaw)|\(effectiveBgHex)|\(effectiveTextHex)|\(fontFamilyRaw)|\(customFontFileName)|\(pageTurnStyleRaw)|\(fontSize)|\(fontWeight)|\(lineHeight)|\(paragraphSpacing)|\(letterSpacing)|\(firstLineIndent)|\(marginTop)|\(marginBottom)|\(marginLeft)|\(marginRight)|\(justifyText)|\(showStatusFooter)"
    }

    func resetMargins() {
        marginTop = 56
        marginBottom = 44
        marginLeft = 22
        marginRight = 22
    }

    func resolvedUIFont(size: CGFloat, weight: Int) -> UIFont {
        let uiWeight: UIFont.Weight = {
            switch weight {
            case ...340: return .light
            case 450...540: return .medium
            case 550...: return .semibold
            default: return .regular
            }
        }()

        if fontFamily == .custom, let psName = registerCustomFontIfNeeded(),
           let custom = UIFont(name: psName, size: size) {
            return custom
        }

        let candidates: [String]
        switch fontFamily {
        case .songti:
            if weight >= 550 {
                candidates = ["STSongti-SC-Bold", "SongtiSC-Bold", "STSongti-SC-Regular", "STSong", "Georgia-Bold"]
            } else if weight <= 340 {
                candidates = ["STSongti-SC-Light", "SongtiSC-Light", "STSongti-SC-Regular", "STSong", "Georgia"]
            } else {
                candidates = ["STSongti-SC-Regular", "SongtiSC-Regular", "STSong", "Georgia"]
            }
        case .kaiti:
            candidates = weight >= 550
                ? ["STKaitiSC-Bold", "KaitiSC-Bold", "STKaitiSC-Regular", "STKaiti"]
                : ["STKaitiSC-Regular", "KaitiSC-Regular", "STKaiti"]
        case .fangsong:
            candidates = ["STFangsong", "STSongti-SC-Light", "STSong"]
        case .pingfang:
            return UIFont.systemFont(ofSize: size, weight: uiWeight)
        case .rounded:
            let sys = UIFont.systemFont(ofSize: size, weight: uiWeight)
            if let desc = sys.fontDescriptor.withDesign(.rounded) {
                return UIFont(descriptor: desc, size: size)
            }
            return sys
        case .custom:
            candidates = ["STSongti-SC-Regular", "STSong"]
        }

        for name in candidates {
            if let font = UIFont(name: name, size: size) {
                return font
            }
        }
        return UIFont.systemFont(ofSize: size, weight: uiWeight)
    }

    private func registerCustomFontIfNeeded() -> String? {
        guard let url = customFontURL else { return nil }
        if registeredCustomFontPath == url.path, let cached = registeredCustomFontName {
            return cached
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        guard let provider = CGDataProvider(url: url as CFURL),
              let cgFont = CGFont(provider),
              let psName = cgFont.postScriptName as String? else {
            return nil
        }
        registeredCustomFontPath = url.path
        registeredCustomFontName = psName
        return psName
    }

    func importCustomFont(from sourceURL: URL) -> Bool {
        try? FileManager.default.createDirectory(at: customFontsDirectory, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.lowercased()
        guard ["ttf", "otf"].contains(ext) else { return false }

        let destName = sourceURL.lastPathComponent
        let destURL = customFontsDirectory.appendingPathComponent(destName)
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }

        do {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            registeredCustomFontPath = ""
            registeredCustomFontName = nil
            customFontFileName = destName
            fontFamily = .custom
            _ = registerCustomFontIfNeeded()
            return true
        } catch {
            return false
        }
    }

    private init() {}
}

// MARK: - Reading Progress Model & SQLite-Backed Store

struct BookReadingProgress: Codable, Equatable {
    var bookId: UUID
    var chapterIndex: Int
    var scrollRatio: Double
    var totalChapters: Int
    var chapterTitle: String
    var updatedAt: Date

    var overallPercentage: Int {
        let total = max(totalChapters, 1)
        let clampedChapter = min(max(chapterIndex, 0), total - 1)
        let clampedScroll = min(max(scrollRatio, 0), 1)
        let exact = (Double(clampedChapter) + clampedScroll) / Double(total)
        return min(max(Int((exact * 100.0).rounded()), 1), 100)
    }
}

@MainActor
final class ReadingProgressStore: ObservableObject {
    static let shared = ReadingProgressStore()

    @Published private(set) var progressMap: [UUID: BookReadingProgress] = [:]

    private var legacyFileURL: URL {
        DownloadManager.documentsDirectory.appendingPathComponent("reading_progress.json")
    }

    private init() {
        reloadFromDatabase()
        migrateLegacyJSONIfNeeded()
    }

    func reloadFromDatabase() {
        let items = ReaderDatabase.shared.fetchAllProgress()
        var map: [UUID: BookReadingProgress] = [:]
        for item in items {
            map[item.bookId] = item
        }
        progressMap = map
    }

    func progress(for bookId: UUID) -> BookReadingProgress? {
        progressMap[bookId]
    }

    func updateProgress(
        bookId: UUID,
        chapterIndex: Int,
        scrollRatio: Double,
        totalChapters: Int,
        chapterTitle: String
    ) {
        let record = BookReadingProgress(
            bookId: bookId,
            chapterIndex: max(chapterIndex, 0),
            scrollRatio: min(max(scrollRatio, 0), 1),
            totalChapters: max(totalChapters, 1),
            chapterTitle: chapterTitle,
            updatedAt: Date()
        )

        if let existing = progressMap[bookId],
           existing.chapterIndex == record.chapterIndex,
           existing.totalChapters == record.totalChapters,
           existing.overallPercentage == record.overallPercentage,
           abs(existing.scrollRatio - record.scrollRatio) < 0.02 {
            return
        }

        progressMap[bookId] = record
        ReaderDatabase.shared.upsertProgress(record)
    }

    func removeProgress(for bookId: UUID) {
        progressMap.removeValue(forKey: bookId)
        ReaderDatabase.shared.deleteBookData(bookId: bookId)
    }

    private func migrateLegacyJSONIfNeeded() {
        guard FileManager.default.fileExists(atPath: legacyFileURL.path),
              let data = try? Data(contentsOf: legacyFileURL),
              let decoded = try? JSONDecoder().decode([String: BookReadingProgress].self, from: data) else {
            return
        }
        for (key, value) in decoded {
            if let uuid = UUID(uuidString: key), progressMap[uuid] == nil {
                progressMap[uuid] = value
                ReaderDatabase.shared.upsertProgress(value)
            }
        }
        try? FileManager.default.removeItem(at: legacyFileURL)
    }
}
