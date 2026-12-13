import SwiftUI

// MARK: - Unified In-App Reader Container

struct BookReaderContainerView: View {
    let book: DownloadedBook

    private var detectedFormat: BookFormatKind {
        let ext = book.fileURL.pathExtension.lowercased()
        if !ext.isEmpty {
            let fromExt = BookFormatKind.detect(fromFilenameOrType: ext)
            if fromExt != .other { return fromExt }
        }
        return book.formatKind
    }

    var body: some View {
        Group {
            switch detectedFormat {
            case .epub, .txt, .fb2, .mobi:
                UnifiedReaderView(book: book, format: detectedFormat)
            case .pdf:
                PDFKitReaderView(book: book)
            default:
                UnsupportedFormatReaderView(book: book)
            }
        }
        .statusBarHidden(false)
    }
}

// MARK: - Fallback for Encrypted / Legacy Formats (AZW3 / CBZ)

private struct UnsupportedFormatReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sourceStore: SourceStore

    let book: DownloadedBook
    @State private var showShare = false
    @State private var showQuickLook = false

    private var accent: Color { sourceStore.currentTheme.primaryColor }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 20) {
                HStack {
                    Button {
                        HapticEngine.shared.play(.glassTap)
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .liquidGlassCapsule(tintOpacity: 0.1)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(scale: 0.92))
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)

                Spacer()

                VStack(spacing: 16) {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(accent)

                    Text(book.title)
                        .font(.system(size: 20, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

                    Text("当前文件为 \(book.format) 格式。内置旗舰阅读器支持 EPUB / PDF / TXT / FB2 / 无DRM MOBI 精排阅读，该格式可通过系统预览或外部阅读器打开。")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(.white.opacity(0.68))
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)

                    HStack(spacing: 12) {
                        Button {
                            HapticEngine.shared.play(.glassTap)
                            showQuickLook = true
                        } label: {
                            Text("系统快速预览")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 11)
                                .liquidGlassCapsule(tintOpacity: 0.08)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(scale: 0.96))

                        Button {
                            HapticEngine.shared.play(.glassTap)
                            showShare = true
                        } label: {
                            Text("外部应用打开")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 11)
                                .background(accent, in: Capsule())
                        }
                        .buttonStyle(LiquidGlassButtonStyle(scale: 0.96))
                    }
                    .padding(.top, 6)
                }
                .padding(24)
                .liquidGlass(cornerRadius: 24)
                .padding(.horizontal, 20)

                Spacer()
            }
        }
        .sheet(isPresented: $showShare) {
            ActivityShareSheet(items: [book.fileURL])
        }
        .sheet(isPresented: $showQuickLook) {
            QuickLookSheet(fileURL: book.fileURL)
        }
    }
}

// MARK: - Shared Liquid Glass Reader Overlay Bar (Legacy Helper)

struct ReaderTopGlassBar: View {
    let title: String
    let subtitle: String
    let isDark: Bool
    let accent: Color
    var showTOCButton: Bool = true
    var showTypographyButton: Bool = true
    let onClose: () -> Void
    let onTOC: () -> Void
    let onTypography: () -> Void
    let onShare: () -> Void

    private var foreground: Color {
        isDark ? .white : Color(red: 0.12, green: 0.14, blue: 0.18)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(foreground)
                    .frame(width: 34, height: 34)
                    .background(foreground.opacity(0.08), in: Circle())
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .serif))
                    .foregroundStyle(foreground)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(foreground.opacity(0.6))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if showTOCButton {
                Button(action: onTOC) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(foreground)
                        .frame(width: 34, height: 34)
                        .background(foreground.opacity(0.08), in: Circle())
                }
            }

            if showTypographyButton {
                Button(action: onTypography) {
                    Image(systemName: "textformat.size")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 34, height: 34)
                        .background(accent.opacity(0.14), in: Circle())
                }
            }

            Button(action: onShare) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(foreground)
                    .frame(width: 34, height: 34)
                    .background(foreground.opacity(0.08), in: Circle())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .liquidGlassCapsule(
            tint: isDark ? .white : .black,
            tintOpacity: isDark ? 0.09 : 0.04,
            borderOpacity: isDark ? 0.36 : 0.18
        )
    }
}
