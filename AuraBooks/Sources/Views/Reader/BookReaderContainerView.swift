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
            case .epub:
                EPUBReaderView(book: book)
            case .pdf:
                PDFKitReaderView(book: book)
            case .txt, .fb2:
                PlainTextReaderView(book: book, isFB2: detectedFormat == .fb2)
            default:
                UnsupportedFormatReaderView(book: book)
            }
        }
        .statusBarHidden(false)
    }
}

// MARK: - Fallback for Legacy Binary Formats (MOBI / AZW3 / CBZ)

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
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .liquidGlassCapsule(tintOpacity: 0.1)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.92))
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

                    Text("当前文件为 \(book.format) 格式。内置原生阅读器支持 EPUB / PDF / TXT / FB2 直接精排阅读，该格式可通过系统预览或外部分发阅读。")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(.white.opacity(0.68))
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)

                    HStack(spacing: 12) {
                        Button {
                            showQuickLook = true
                        } label: {
                            Text("系统快速预览")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 11)
                                .liquidGlassCapsule(tintOpacity: 0.08)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.96))

                        Button {
                            showShare = true
                        } label: {
                            Text("外部应用打开")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 11)
                                .background(accent, in: Capsule())
                        }
                        .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.96))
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

// MARK: - Shared Liquid Glass Reader Overlay Bar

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
            .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.92))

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
                .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.92))
            }

            if showTypographyButton {
                Button(action: onTypography) {
                    Image(systemName: "textformat.size")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 34, height: 34)
                        .background(accent.opacity(0.14), in: Circle())
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.92))
            }

            Button(action: onShare) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(foreground)
                    .frame(width: 34, height: 34)
                    .background(foreground.opacity(0.08), in: Circle())
            }
            .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.92))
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

// MARK: - Shared Typography & Theme Sheet

struct ReaderTypographySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store = ReadingProgressStore.shared

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("阅读排版与主题")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("完成") {
                        dismiss()
                    }
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(store.currentTheme.accentColor)
                }
                .padding(.top, 16)

                // Theme circles
                HStack(spacing: 12) {
                    ForEach(ReaderTheme.allCases) { theme in
                        let selected = store.currentTheme == theme
                        Button {
                            store.currentTheme = theme
                        } label: {
                            VStack(spacing: 6) {
                                Circle()
                                    .fill(theme.backgroundColor)
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Circle().strokeBorder(
                                            selected ? theme.accentColor : Color.white.opacity(0.3),
                                            lineWidth: selected ? 2.5 : 1
                                        )
                                    )
                                Text(theme.displayName)
                                    .font(.system(size: 11, weight: selected ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(selected ? .white : .white.opacity(0.65))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .liquidGlass(
                                cornerRadius: 16,
                                tint: selected ? theme.accentColor : .white,
                                tintOpacity: selected ? 0.14 : 0.04
                            )
                        }
                        .buttonStyle(LiquidGlassButtonStyle(haptic: .pillSwitch, scale: 0.95))
                    }
                }

                // Font size controls
                VStack(spacing: 10) {
                    HStack {
                        Text("字号")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.75))
                        Spacer()
                        Text("\(Int(store.fontSize)) pt")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }

                    HStack(spacing: 12) {
                        Button {
                            store.fontSize = max(14, store.fontSize - 1)
                        } label: {
                            Text("A-")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 48, height: 36)
                                .liquidGlassCapsule(tintOpacity: 0.08)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.94))

                        Slider(value: $store.fontSize, in: 14...28, step: 1)
                            .tint(store.currentTheme.accentColor)
                            .onChange(of: store.fontSize) { _ in
                                HapticEngine.shared.play(.softTick)
                            }

                        Button {
                            store.fontSize = min(28, store.fontSize + 1)
                        } label: {
                            Text("A+")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 48, height: 36)
                                .liquidGlassCapsule(tintOpacity: 0.08)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.94))
                    }
                }
                .padding(14)
                .liquidGlass(cornerRadius: 18, tintOpacity: 0.055)

                // Line height + Font family
                HStack(spacing: 10) {
                    ForEach([
                        (label: "紧凑", value: 1.45),
                        (label: "舒适", value: 1.75),
                        (label: "疏朗", value: 2.05)
                    ], id: \.value) { opt in
                        let selected = abs(store.lineHeight - opt.value) < 0.08
                        Button {
                            store.lineHeight = opt.value
                        } label: {
                            Text(opt.label)
                                .font(.system(size: 12, weight: selected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(selected ? .black : .white.opacity(0.8))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    selected ? Color.white : Color.white.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                        }
                        .buttonStyle(LiquidGlassButtonStyle(haptic: .pillSwitch, scale: 0.95))
                    }

                    Button {
                        store.useSerif.toggle()
                    } label: {
                        Text(store.useSerif ? "衬线宋体" : "现代圆体")
                            .font(.system(size: 12, weight: .bold, design: store.useSerif ? .serif : .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .liquidGlass(cornerRadius: 12, tintOpacity: 0.1)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(haptic: .pillSwitch, scale: 0.95))
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 18)
        }
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
    }
}
