import SwiftUI

struct NativeScrollBookView: View {
    @ObservedObject private var settings = ReaderSettingsStore.shared

    let chapterIndex: Int
    let totalChapters: Int
    let chapterTitle: String
    let blocks: [ChapterContentBlock]
    let ttsSentence: String

    let onTapCenterChrome: () -> Void
    let onRequestChapterDelta: (_ delta: Int) -> Void

    private var accent: Color { settings.effectiveAccentColor }

    private var bodyFont: Font {
        Font(settings.resolvedUIFont(size: CGFloat(settings.fontSize), weight: settings.fontWeight))
    }

    private var headingFont: Font {
        Font(settings.resolvedUIFont(size: CGFloat(settings.fontSize) + 5, weight: max(settings.fontWeight, 600)))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: CGFloat(settings.paragraphSpacing)) {
                    Color.clear
                        .frame(height: 1)
                        .id("scroll_chapter_top")

                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        switch block {
                        case .heading(_, let text):
                            Text(text)
                                .font(headingFont)
                                .foregroundStyle(settings.effectiveTextColor)
                                .padding(.top, 8)
                                .padding(.bottom, 4)

                        case .paragraph(let text):
                            let indent = String(repeating: "\u{3000}", count: max(0, Int(settings.firstLineIndent.rounded())))
                            let isTTSActive = !ttsSentence.isEmpty && text.contains(String(ttsSentence.prefix(16)))
                            Text(indent + text)
                                .font(bodyFont)
                                .tracking(CGFloat(settings.letterSpacing))
                                .lineSpacing(CGFloat(settings.fontSize * max(0, settings.lineHeight - 1.0)))
                                .foregroundStyle(settings.effectiveTextColor.opacity(0.95))
                                .padding(.vertical, isTTSActive ? 4 : 0)
                                .padding(.horizontal, isTTSActive ? 6 : 0)
                                .background(
                                    isTTSActive ? accent.opacity(0.22) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)

                        case .image(let url):
                            if let uiImg = UIImage(contentsOfFile: url.path) {
                                Image(uiImage: uiImg)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .padding(.vertical, 8)
                            }
                        }
                    }

                    // Bottom Chapter Switcher
                    HStack(spacing: 12) {
                        if chapterIndex > 0 {
                            Button {
                                HapticEngine.shared.play(.pillSwitch)
                                onRequestChapterDelta(-1)
                            } label: {
                                Text("← 上一章")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(settings.effectiveTextColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(settings.effectiveTextColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }

                        if chapterIndex + 1 < totalChapters {
                            Button {
                                HapticEngine.shared.play(.pillSwitch)
                                onRequestChapterDelta(1)
                            } label: {
                                Text("下一章 →")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                    }
                    .padding(.top, 20)
                }
                .padding(.top, max(0, CGFloat(settings.marginTop)))
                .padding(.bottom, max(0, CGFloat(settings.marginBottom)))
                .padding(.leading, max(0, CGFloat(settings.marginLeft)))
                .padding(.trailing, max(0, CGFloat(settings.marginRight)))
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onTapCenterChrome()
            }
            .onChange(of: chapterIndex) { _ in
                proxy.scrollTo("scroll_chapter_top", anchor: .top)
            }
        }
    }
}
