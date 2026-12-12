import Foundation
import SwiftUI

// MARK: - Reader Theme Palette

enum ReaderTheme: String, CaseIterable, Identifiable {
    case obsidian
    case sepia
    case paper
    case sage

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .obsidian: return "曜石暗夜"
        case .sepia: return "羊皮暖纸"
        case .paper: return "纯净白昼"
        case .sage: return "松烟护眼"
        }
    }

    var isDark: Bool {
        self == .obsidian
    }

    var backgroundColor: Color {
        switch self {
        case .obsidian: return Color(red: 0.043, green: 0.055, blue: 0.090)
        case .sepia: return Color(red: 0.957, green: 0.925, blue: 0.847)
        case .paper: return Color(red: 0.980, green: 0.980, blue: 0.988)
        case .sage: return Color(red: 0.863, green: 0.910, blue: 0.839)
        }
    }

    var textColor: Color {
        switch self {
        case .obsidian: return Color(red: 0.894, green: 0.910, blue: 0.949)
        case .sepia: return Color(red: 0.212, green: 0.169, blue: 0.125)
        case .paper: return Color(red: 0.102, green: 0.114, blue: 0.141)
        case .sage: return Color(red: 0.122, green: 0.180, blue: 0.137)
        }
    }

    var accentColor: Color {
        switch self {
        case .obsidian: return Color(red: 0.431, green: 0.906, blue: 0.976)
        case .sepia: return Color(red: 0.549, green: 0.353, blue: 0.169)
        case .paper: return Color(red: 0.145, green: 0.388, blue: 0.922)
        case .sage: return Color(red: 0.176, green: 0.416, blue: 0.310)
        }
    }

    var backgroundHex: String {
        switch self {
        case .obsidian: return "#0B0E17"
        case .sepia: return "#F4ECD8"
        case .paper: return "#FAFAFC"
        case .sage: return "#DCE8D6"
        }
    }

    var textHex: String {
        switch self {
        case .obsidian: return "#E4E8F2"
        case .sepia: return "#362B20"
        case .paper: return "#1A1D24"
        case .sage: return "#1F2E23"
        }
    }

    var accentHex: String {
        switch self {
        case .obsidian: return "#6EE7F9"
        case .sepia: return "#8C5A2B"
        case .paper: return "#2563EB"
        case .sage: return "#2D6A4F"
        }
    }

    var uiBackgroundColor: UIColor {
        switch self {
        case .obsidian: return UIColor(red: 0.043, green: 0.055, blue: 0.090, alpha: 1)
        case .sepia: return UIColor(red: 0.957, green: 0.925, blue: 0.847, alpha: 1)
        case .paper: return UIColor(red: 0.980, green: 0.980, blue: 0.988, alpha: 1)
        case .sage: return UIColor(red: 0.863, green: 0.910, blue: 0.839, alpha: 1)
        }
    }
}

// MARK: - Dedicated Typography & Theme Store (Isolated from Scroll Progress)

@MainActor
final class ReaderSettingsStore: ObservableObject {
    static let shared = ReaderSettingsStore()

    @AppStorage("aura_reader_theme") var themeRaw: String = ReaderTheme.obsidian.rawValue
    @AppStorage("aura_reader_font_size") var fontSize: Double = 18
    @AppStorage("aura_reader_line_height") var lineHeight: Double = 1.75
    @AppStorage("aura_reader_use_serif") var useSerif: Bool = true

    var currentTheme: ReaderTheme {
        get { ReaderTheme(rawValue: themeRaw) ?? .obsidian }
        set { themeRaw = newValue.rawValue }
    }

    private init() {}
}

// MARK: - Reading Progress Model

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

// MARK: - Persistent Progress Store (Debounced Background Writes)

@MainActor
final class ReadingProgressStore: ObservableObject {
    static let shared = ReadingProgressStore()

    @Published private(set) var progressMap: [UUID: BookReadingProgress] = [:]

    private var pendingSaveWork: DispatchWorkItem?
    private let ioQueue = DispatchQueue(label: "dev.aurabooks.progress.io", qos: .utility)

    private var fileURL: URL {
        DownloadManager.documentsDirectory.appendingPathComponent("reading_progress.json")
    }

    private init() {
        load()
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
        scheduleDebouncedSave()
    }

    func removeProgress(for bookId: UUID) {
        if progressMap.removeValue(forKey: bookId) != nil {
            scheduleDebouncedSave()
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: BookReadingProgress].self, from: data) else {
            progressMap = [:]
            return
        }
        var map: [UUID: BookReadingProgress] = [:]
        for (key, value) in decoded {
            if let uuid = UUID(uuidString: key) {
                map[uuid] = value
            }
        }
        progressMap = map
    }

    private func scheduleDebouncedSave() {
        pendingSaveWork?.cancel()
        let snapshot = progressMap
        let targetURL = fileURL
        let work = DispatchWorkItem {
            var raw: [String: BookReadingProgress] = [:]
            for (key, value) in snapshot {
                raw[key.uuidString] = value
            }
            if let data = try? JSONEncoder().encode(raw) {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
        pendingSaveWork = work
        ioQueue.asyncAfter(deadline: .now() + 0.65, execute: work)
    }
}
