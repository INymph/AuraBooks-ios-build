import SwiftUI

struct StudioSettingsView: View {
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var hapticEngine: HapticEngine
    @ObservedObject private var aiService = AICompanionService.shared
    @ObservedObject private var annotationStore = AnnotationStore.shared

    @State private var editingWebEngine: WebSearchEngineItem?
    @State private var showNewWebEngine: Bool = false

    @State private var editingOPDS: OPDSSourceItem?
    @State private var showNewOPDS: Bool = false

    @State private var webdavStatus: String?
    @State private var isSyncingWebDAV: Bool = false
    @State private var showBackupSheet: Bool = false
    @State private var showResetAlert: Bool = false

    private var accent: Color {
        sourceStore.currentTheme.primaryColor
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("书源与质感")
                        .font(.system(size: 30, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                    Text("自定义网页搜索项、OPDS 书库、液态玻璃光晕与 Core Haptics 触感")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                }

                webEnginesSection
                nativeAndOPDSSection
                aiAndWebDAVSection
                hapticsStudioSection
                themeSection
                backupSection
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 108)
        }
        .sheet(isPresented: $showNewWebEngine) {
            EditWebEngineSheet(existing: nil) { newItem in
                sourceStore.upsertWebEngine(newItem)
                HapticEngine.shared.play(.downloadComplete)
            }
        }
        .sheet(item: $editingWebEngine) { item in
            EditWebEngineSheet(existing: item) { updated in
                sourceStore.upsertWebEngine(updated)
                HapticEngine.shared.play(.glassTap)
            }
        }
        .sheet(isPresented: $showNewOPDS) {
            EditOPDSSheet(existing: nil) { newItem in
                sourceStore.upsertOPDSSource(newItem)
                HapticEngine.shared.play(.downloadComplete)
            }
        }
        .sheet(item: $editingOPDS) { item in
            EditOPDSSheet(existing: item) { updated in
                sourceStore.upsertOPDSSource(updated)
                HapticEngine.shared.play(.glassTap)
            }
        }
        .sheet(isPresented: $showBackupSheet) {
            SourceBackupSheet()
        }
        .alert("恢复默认配置？", isPresented: $showResetAlert) {
            Button("取消", role: .cancel) {}
            Button("恢复默认", role: .destructive) {
                sourceStore.resetDefaults()
                HapticEngine.shared.play(.pillSwitch)
            }
        } message: {
            Text("将重置网页搜索项与 OPDS 列表为初始开放书源配置（不会删除本地书架文件）。")
        }
    }

    // MARK: - 1. Custom Web Search Engines

    private var webEnginesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                GlassSectionHeader(title: "自定义网页搜索项", trailing: "支持 {q} 关键词占位符")
            }

            VStack(spacing: 10) {
                ForEach($sourceStore.webEngines) { $engine in
                    HStack(spacing: 12) {
                        Button {
                            editingWebEngine = engine
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: engine.iconSystemName)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(engine.isEnabled ? accent : .white.opacity(0.4))
                                    .frame(width: 34, height: 34)
                                    .background(Color.white.opacity(0.07), in: Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(engine.name)
                                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                                            .foregroundStyle(.white)
                                        if engine.isPinned {
                                            Text("置顶")
                                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                                .foregroundStyle(accent)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(accent.opacity(0.15), in: Capsule())
                                        }
                                    }
                                    Text(engine.urlTemplate)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.45))
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.98))

                        Toggle("", isOn: $engine.isEnabled)
                            .labelsHidden()
                            .tint(accent)
                            .onChange(of: engine.isEnabled) { _ in
                                HapticEngine.shared.play(.pillSwitch)
                            }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .liquidGlassCard(cornerRadius: 18, tintOpacity: 0.05)
                    .contextMenu {
                        Button {
                            editingWebEngine = engine
                        } label: {
                            Label("编辑搜索模板", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            sourceStore.deleteWebEngine(id: engine.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }

                Button {
                    showNewWebEngine = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 16))
                        Text("添加网页搜索项（例如自定搜索页 {q}）")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .liquidGlassCard(cornerRadius: 18, tint: accent, tintOpacity: 0.11, borderOpacity: 0.45)
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.98))
            }
        }
    }

    // MARK: - 2. Native APIs & OPDS

    private var nativeAndOPDSSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassSectionHeader(title: "原生开放书源与 OPDS 书库")

            VStack(spacing: 10) {
                toggleCard(
                    title: "Internet Archive 中文公开馆藏",
                    subtitle: "66 万+ 中文扫描与公版电子书（动态探测 EPUB/PDF）",
                    isOn: $sourceStore.enableIAZH
                )

                toggleCard(
                    title: "中文维基文库 (Wikisource)",
                    subtitle: "古典文学与公版全集（支持一键提取全文 TXT）",
                    isOn: $sourceStore.enableWikisource
                )

                toggleCard(
                    title: "Project Gutenberg 官方 OPDS",
                    subtitle: "经典公版中文及多语种 EPUB / TXT 直链",
                    isOn: $sourceStore.enableGutenberg
                )

                toggleCard(
                    title: "Open Library",
                    subtitle: "全球开放图书馆目录检索",
                    isOn: $sourceStore.enableOpenLibrary
                )

                ForEach($sourceStore.opdsSources) { $opds in
                    HStack(spacing: 12) {
                        Button {
                            editingOPDS = opds
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(opds.name)
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                Text(opds.feedURL)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.45))
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.98))

                        Toggle("", isOn: $opds.isEnabled)
                            .labelsHidden()
                            .tint(accent)
                            .onChange(of: opds.isEnabled) { _ in
                                HapticEngine.shared.play(.pillSwitch)
                            }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .liquidGlassCard(cornerRadius: 18, tintOpacity: 0.05)
                    .contextMenu {
                        Button {
                            editingOPDS = opds
                        } label: {
                            Label("编辑 OPDS 书源", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            sourceStore.deleteOPDSSource(id: opds.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }

                Button {
                    showNewOPDS = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "server.rack")
                            .font(.system(size: 14))
                        Text("添加 OPDS 书库（Calibre-Web / Kavita 等）")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .liquidGlassCard(cornerRadius: 18, tintOpacity: 0.06)
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.98))
            }
        }
    }

    // MARK: - 3. AI Companion & WebDAV Sync

    private var aiAndWebDAVSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassSectionHeader(title: "AI 伴读与 WebDAV 云同步")

            VStack(spacing: 12) {
                // AI Companion config
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("AI 伴读接口 (OpenAI 兼容)", systemImage: "sparkles")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                        Spacer()
                        Text(aiService.isConfigured ? "已配置" : "未填 Key")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(aiService.isConfigured ? accent : .white.opacity(0.45))
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(AIProviderPreset.allCases) { preset in
                                Button(preset.displayName) {
                                    aiService.applyPreset(preset)
                                    HapticEngine.shared.play(.pillSwitch)
                                }
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(aiService.baseURL == preset.baseURL ? .black : .white.opacity(0.8))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(aiService.baseURL == preset.baseURL ? accent : Color.white.opacity(0.08), in: Capsule())
                            }
                        }
                    }

                    TextField("Base URL", text: $aiService.baseURL)
                        .font(.system(size: 12, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(.white)
                        .padding(9)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                    HStack(spacing: 8) {
                        SecureField("API Key (sk-...)", text: $aiService.apiKey)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(9)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                        TextField("模型", text: $aiService.model)
                            .font(.system(size: 12, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(.white)
                            .frame(width: 116)
                            .padding(9)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 18, tintOpacity: 0.055)

                // WebDAV incremental sync
                VStack(alignment: .leading, spacing: 8) {
                    Label("WebDAV 增量同步 (SQLite 笔记/书签/进度)", systemImage: "icloud.and.arrow.up")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    TextField("WebDAV 地址 (如 https://dav.jianguoyun.com/dav/)", text: $annotationStore.webdavURL)
                        .font(.system(size: 12, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .foregroundStyle(.white)
                        .padding(9)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                    HStack(spacing: 8) {
                        TextField("账号", text: $annotationStore.webdavUser)
                            .font(.system(size: 12, design: .rounded))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(.white)
                            .padding(9)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                        SecureField("应用密码", text: $annotationStore.webdavPass)
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(9)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    }

                    HStack(spacing: 10) {
                        Button {
                            isSyncingWebDAV = true
                            Task {
                                webdavStatus = await annotationStore.syncWebDAVUpload()
                                isSyncingWebDAV = false
                                HapticEngine.shared.play(.downloadComplete)
                            }
                        } label: {
                            Text("上传云端备份")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .disabled(isSyncingWebDAV)

                        Button {
                            isSyncingWebDAV = true
                            Task {
                                webdavStatus = await annotationStore.syncWebDAVDownload()
                                isSyncingWebDAV = false
                                HapticEngine.shared.play(.downloadComplete)
                            }
                        } label: {
                            Text("从云端恢复")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .disabled(isSyncingWebDAV)
                    }

                    if let webdavStatus {
                        Text(webdavStatus)
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(accent)
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 18, tintOpacity: 0.055)
            }
        }
    }

    // MARK: - 4. Advanced Core Haptics Studio

    private var hapticsStudioSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassSectionHeader(title: "高级震动反馈 (Core Haptics)", trailing: "Taptic Engine")

            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启用精密触感波形")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("针对切换、搜索、下载入库定制独立瞬态波形")
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(.white.opacity(0.52))
                    }
                    Spacer()
                    Toggle("", isOn: $hapticEngine.isEnabled)
                        .labelsHidden()
                        .tint(accent)
                        .onChange(of: hapticEngine.isEnabled) { enabled in
                            if enabled { HapticEngine.shared.play(.downloadComplete) }
                        }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("触感强度")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.75))
                        Spacer()
                        Text("\(Int(hapticEngine.intensity * 100))%")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(accent)
                    }
                    Slider(value: $hapticEngine.intensity, in: 0.3...1.0, step: 0.05)
                        .tint(accent)
                        .onChange(of: hapticEngine.intensity) { _ in
                            HapticEngine.shared.play(.softTick)
                        }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("轻触试振不同波形")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.5))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(HapticWaveform.allCases) { wave in
                                Button {
                                    HapticEngine.shared.play(wave)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(wave.displayName)
                                            .font(.system(size: 12, weight: .bold, design: .rounded))
                                            .foregroundStyle(.white)
                                        Text(wave.subtitle)
                                            .font(.system(size: 10, design: .rounded))
                                            .foregroundStyle(.white.opacity(0.5))
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .liquidGlassCard(cornerRadius: 14, tint: accent, tintOpacity: 0.08)
                                }
                                .buttonStyle(LiquidGlassButtonStyle(scale: 0.94))
                            }
                        }
                    }
                }
            }
            .padding(16)
            .liquidGlassCard(cornerRadius: 20, tintOpacity: 0.055)
        }
    }

    // MARK: - 4. Liquid Glass Ambient Theme

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassSectionHeader(title: "液态玻璃光晕")

            HStack(spacing: 10) {
                ForEach(GlassAuraTheme.allCases) { theme in
                    let isSelected = sourceStore.currentTheme == theme
                    Button {
                        sourceStore.currentTheme = theme
                    } label: {
                        VStack(spacing: 8) {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [theme.primaryColor, theme.secondaryColor],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 26, height: 26)
                                .overlay(
                                    Circle().strokeBorder(Color.white.opacity(isSelected ? 0.9 : 0.25), lineWidth: isSelected ? 2 : 0.8)
                                )

                            Text(theme.displayName)
                                .font(.system(size: 11, weight: isSelected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(isSelected ? theme.primaryColor : .white.opacity(0.75))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .liquidGlassCard(
                            cornerRadius: 16,
                            tint: isSelected ? theme.primaryColor : .white,
                            tintOpacity: isSelected ? 0.14 : 0.04,
                            borderOpacity: isSelected ? 0.55 : 0.22
                        )
                    }
                    .buttonStyle(LiquidGlassButtonStyle(scale: 0.95))
                }
            }
        }
    }

    // MARK: - 5. Backup & Reset

    private var backupSection: some View {
        HStack(spacing: 12) {
            Button {
                HapticEngine.shared.play(.glassTap)
                showBackupSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down.on.square")
                    Text("网址 / JSON 导入书源")
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.06)
            }
            .buttonStyle(LiquidGlassButtonStyle(scale: 0.97))

            Button {
                HapticEngine.shared.play(.softTick)
                showResetAlert = true
            } label: {
                Text("重置默认")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.04)
            }
            .buttonStyle(LiquidGlassButtonStyle(scale: 0.97))
        }
    }

    private func toggleCard(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(accent)
                .onChange(of: isOn.wrappedValue) { _ in
                    HapticEngine.shared.play(.pillSwitch)
                }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .liquidGlassCard(cornerRadius: 18, tintOpacity: 0.05)
    }
}

// MARK: - Edit / Add Web Search Engine Sheet

struct EditWebEngineSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sourceStore: SourceStore

    let existing: WebSearchEngineItem?
    let onSave: (WebSearchEngineItem) -> Void

    @State private var name: String
    @State private var urlTemplate: String
    @State private var subtitle: String
    @State private var iconSystemName: String
    @State private var isPinned: Bool
    @State private var isEnabled: Bool

    private let iconOptions = [
        "globe", "magnifyingglass.circle", "books.vertical",
        "building.columns", "text.book.closed", "sparkles", "safari", "doc.text.magnifyingglass"
    ]

    init(existing: WebSearchEngineItem?, onSave: @escaping (WebSearchEngineItem) -> Void) {
        self.existing = existing
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _urlTemplate = State(initialValue: existing?.urlTemplate ?? "")
        _subtitle = State(initialValue: existing?.subtitle ?? "自定义网页搜索项")
        _iconSystemName = State(initialValue: existing?.iconSystemName ?? "globe")
        _isPinned = State(initialValue: existing?.isPinned ?? true)
        _isEnabled = State(initialValue: existing?.isEnabled ?? true)
    }

    private var accent: Color { sourceStore.currentTheme.primaryColor }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 18) {
                HStack {
                    Button("取消") { dismiss() }
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text(existing == nil ? "添加网页搜索项" : "编辑网页搜索项")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("保存") {
                        let item = WebSearchEngineItem(
                            id: existing?.id ?? UUID(),
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            urlTemplate: urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines),
                            iconSystemName: iconSystemName,
                            subtitle: subtitle.trimmingCharacters(in: .whitespacesAndNewlines),
                            isEnabled: isEnabled,
                            isPinned: isPinned
                        )
                        onSave(item)
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(isValid ? accent : .white.opacity(0.3))
                    .disabled(!isValid)
                }
                .padding(.top, 18)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        fieldBlock(title: "显示名称") {
                            TextField("例如：我的检索站", text: $name)
                                .foregroundStyle(.white)
                                .tint(accent)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("搜索 URL 模板")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.65))
                                Spacer()
                                Button {
                                    if !urlTemplate.contains("{q}") {
                                        urlTemplate += "{q}"
                                    }
                                } label: {
                                    Text("插入 {q}")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(accent)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .liquidGlassCapsule(tint: accent, tintOpacity: 0.14)
                                }
                                .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.94))
                            }

                            TextField("https://example.com/search?q={q}", text: $urlTemplate)
                                .font(.system(size: 13, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .foregroundStyle(.white)
                                .tint(accent)
                                .padding(14)
                                .liquidGlass(cornerRadius: 16, tintOpacity: 0.06)

                            Text("提示：用 {q} 代表用户输入的书名关键词；在内置浏览器点击下载链接将自动拦截保存电子书。")
                                .font(.system(size: 11, design: .rounded))
                                .foregroundStyle(.white.opacity(0.48))
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("图标")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.65))

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(iconOptions, id: \.self) { icon in
                                        let selected = iconSystemName == icon
                                        Button {
                                            iconSystemName = icon
                                        } label: {
                                            Image(systemName: icon)
                                                .font(.system(size: 16, weight: .semibold))
                                                .foregroundStyle(selected ? accent : .white.opacity(0.75))
                                                .frame(width: 42, height: 42)
                                                .liquidGlass(
                                                    cornerRadius: 14,
                                                    tint: selected ? accent : .white,
                                                    tintOpacity: selected ? 0.16 : 0.05
                                                )
                                        }
                                        .buttonStyle(LiquidGlassButtonStyle(haptic: .pillSwitch, scale: 0.93))
                                    }
                                }
                            }
                        }

                        Toggle(isOn: $isPinned) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("固定到探索页快捷栏")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                Text("输入关键词后一键直达")
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                        }
                        .tint(accent)
                        .padding(14)
                        .liquidGlass(cornerRadius: 16, tintOpacity: 0.05)

                        if existing != nil {
                            Button(role: .destructive) {
                                if let existing {
                                    sourceStore.deleteWebEngine(id: existing.id)
                                }
                                dismiss()
                            } label: {
                                Text("删除此网页搜索项")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.45))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .liquidGlass(cornerRadius: 16, tint: .red, tintOpacity: 0.08)
                            }
                            .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.98))
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private func fieldBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.65))
            content()
                .padding(14)
                .liquidGlass(cornerRadius: 16, tintOpacity: 0.06)
        }
    }
}

// MARK: - Edit / Add OPDS Source Sheet

struct EditOPDSSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sourceStore: SourceStore

    let existing: OPDSSourceItem?
    let onSave: (OPDSSourceItem) -> Void

    @State private var name: String
    @State private var feedURL: String
    @State private var searchTemplate: String
    @State private var isEnabled: Bool

    init(existing: OPDSSourceItem?, onSave: @escaping (OPDSSourceItem) -> Void) {
        self.existing = existing
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _feedURL = State(initialValue: existing?.feedURL ?? "")
        _searchTemplate = State(initialValue: existing?.searchTemplate ?? "")
        _isEnabled = State(initialValue: existing?.isEnabled ?? true)
    }

    private var accent: Color { sourceStore.currentTheme.primaryColor }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !feedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 18) {
                HStack {
                    Button("取消") { dismiss() }
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text(existing == nil ? "添加 OPDS 书库" : "编辑 OPDS 书库")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("保存") {
                        let item = OPDSSourceItem(
                            id: existing?.id ?? UUID(),
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            feedURL: feedURL.trimmingCharacters(in: .whitespacesAndNewlines),
                            searchTemplate: searchTemplate.trimmingCharacters(in: .whitespacesAndNewlines),
                            isEnabled: isEnabled
                        )
                        onSave(item)
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(isValid ? accent : .white.opacity(0.3))
                    .disabled(!isValid)
                }
                .padding(.top, 18)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("书库名称")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.65))
                            TextField("例如：我的 Calibre-Web", text: $name)
                                .foregroundStyle(.white)
                                .tint(accent)
                                .padding(14)
                                .liquidGlass(cornerRadius: 16, tintOpacity: 0.06)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("OPDS Feed 地址")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.65))
                            TextField("https://example.com/opds", text: $feedURL)
                                .font(.system(size: 13, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .foregroundStyle(.white)
                                .tint(accent)
                                .padding(14)
                                .liquidGlass(cornerRadius: 16, tintOpacity: 0.06)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("搜索模板（可选，包含 {q}）")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.65))
                            TextField("https://example.com/opds/search?query={q}", text: $searchTemplate)
                                .font(.system(size: 13, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .foregroundStyle(.white)
                                .tint(accent)
                                .padding(14)
                                .liquidGlass(cornerRadius: 16, tintOpacity: 0.06)
                        }

                        if existing != nil {
                            Button(role: .destructive) {
                                if let existing {
                                    sourceStore.deleteOPDSSource(id: existing.id)
                                }
                                dismiss()
                            } label: {
                                Text("删除此 OPDS 书库")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.45))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .liquidGlass(cornerRadius: 16, tint: .red, tintOpacity: 0.08)
                            }
                            .buttonStyle(LiquidGlassButtonStyle(haptic: .softTick, scale: 0.98))
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }
}

// MARK: - Source JSON Backup Sheet

private struct SourceBackupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sourceStore: SourceStore

    @State private var remoteURLText: String = ""
    @State private var isImportingURL: Bool = false
    @State private var jsonText: String = ""
    @State private var statusMessage: String?

    private var accent: Color { sourceStore.currentTheme.primaryColor }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 14) {
                HStack {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text("书源导入与 JSON 备份")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("复制") {
                        UIPasteboard.general.string = jsonText
                        statusMessage = "已复制到剪贴板"
                        HapticEngine.shared.play(.glassTap)
                    }
                    .foregroundStyle(accent)
                }
                .padding(.top, 18)

                // Remote URL importer (OPDS or JSON)
                HStack(spacing: 8) {
                    TextField("输入远程书源 JSON / OPDS 网址...", text: $remoteURLText)
                        .font(.system(size: 12, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .foregroundStyle(.white)
                        .tint(accent)

                    Button {
                        let urlToFetch = remoteURLText
                        isImportingURL = true
                        Task {
                            let msg = await sourceStore.importFromRemoteURL(urlToFetch)
                            isImportingURL = false
                            statusMessage = msg
                            jsonText = sourceStore.exportConfigJSON()
                            HapticEngine.shared.play(.downloadComplete)
                        }
                    } label: {
                        if isImportingURL {
                            ProgressView()
                                .tint(.black)
                                .scaleEffect(0.75)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(accent, in: Capsule())
                        } else {
                            Text("拉取导入")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(accent, in: Capsule())
                        }
                    }
                    .disabled(isImportingURL || remoteURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.06)

                TextEditor(text: $jsonText)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .liquidGlassCard(cornerRadius: 18, tintOpacity: 0.05)

                if let statusMessage {
                    Text(statusMessage)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 12) {
                    Button {
                        if let pasted = UIPasteboard.general.string {
                            jsonText = pasted
                        }
                    } label: {
                        Text("从剪贴板粘贴")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.07)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(scale: 0.97))

                    Button {
                        let counts = sourceStore.importFromGenericJSON(jsonText)
                        if counts.addedWeb + counts.addedOPDS > 0 {
                            statusMessage = "导入成功：新增 \(counts.addedWeb) 个网页源、\(counts.addedOPDS) 个 OPDS"
                            HapticEngine.shared.play(.downloadComplete)
                        } else {
                            statusMessage = "未识别到可用书源格式，请检查 JSON"
                            HapticEngine.shared.play(.errorPulse)
                        }
                    } label: {
                        Text("应用此 JSON")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(LiquidGlassButtonStyle(scale: 0.97))
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 22)
        }
        .onAppear {
            jsonText = sourceStore.exportConfigJSON()
        }
    }
}
