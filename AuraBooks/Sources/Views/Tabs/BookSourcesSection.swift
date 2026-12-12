import SwiftUI

// MARK: - 书源（安娜 / Z-Library / 中文公版 / 中文小说）

struct BookSourcesSection: View {
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var hapticEngine: HapticEngine

    @AppStorage("aura_on_annas") private var onAnnas = true
    @AppStorage("aura_on_zlibrary") private var onZLibrary = true
    @AppStorage("aura_on_wikisource") private var onWikisource = true
    @AppStorage("aura_on_ctext") private var onCtext = true
    @AppStorage("aura_on_novel") private var onNovel = true

    // 初值一律留空，真正的状态在 onAppear 里从 @MainActor 单例读取，避免属性初始化器跨 actor
    @State private var annasKey = ""
    @State private var annasMirror = "https://annas-archive.gl"
    @State private var annasBusy = false
    @State private var annasStatus: String?
    @State private var annasLoggedIn = false

    @State private var zlDomain = ""
    @State private var zlCookie = ""
    @State private var zlBusy = false
    @State private var zlStatus: String?

    @State private var novelSelection: Set<String> = []
    @State private var ruleToggles: [String: Bool] = [:]
    @State private var ruleCookies: [String: String] = [:]

    private var accent: Color { sourceStore.currentTheme.primaryColor }

    private let mirrors = ["https://annas-archive.gl", "https://annas-archive.gd", "https://annas-archive.pk"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassSectionHeader(title: "书源", trailing: "App 内直接下载")

            VStack(spacing: 12) {
                annasCard
                zlibraryCard
                publicDomainCard
                novelCard
                webRulesCard
            }
        }
        .onAppear { Task { @MainActor in loadStored() } }
    }

    @MainActor
    private func loadStored() {
        annasKey = AnnasSource.shared.accountKey
        annasMirror = AnnasSource.shared.mirrorBase
        annasLoggedIn = AnnasSource.shared.hasSession
        zlDomain = ZLibrarySource.shared.domain
        zlCookie = ZLibrarySource.shared.cookie
        novelSelection = Set(NovelSiteSource.shared.enabledSites.map(\.id))
        var toggles: [String: Bool] = [:]
        for rule in WebRuleCatalog.all { toggles[rule.id] = WebRuleSource.shared.isEnabled(rule) }
        ruleToggles = toggles
    }

    // MARK: 安娜

    private var annasCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("安娜的档案")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
                Toggle("", isOn: $onAnnas)
                    .labelsHidden()
                    .tint(accent)
                    .onChange(of: onAnnas) { _ in HapticEngine.shared.play(.pillSwitch) }
            }

            HStack(spacing: 8) {
                ForEach(mirrors, id: \.self) { m in
                    Button {
                        annasMirror = m
                        UserDefaults.standard.set(m, forKey: "aura_annas_mirror")
                        HapticEngine.shared.play(.softTick)
                    } label: {
                        Text(m.replacingOccurrences(of: "https://annas-archive.", with: "."))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(annasMirror == m ? .black : .white.opacity(0.8))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(annasMirror == m ? accent : Color.white.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            TextField("会员密钥（可选，填了可走官方直链）", text: $annasKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .liquidGlass(cornerRadius: 14, tintOpacity: 0.05)

            HStack(spacing: 8) {
                Button {
                    Task { await loginAnnas() }
                } label: {
                    HStack(spacing: 6) {
                        if annasBusy { ProgressView().scaleEffect(0.7).tint(.black) }
                        Text(annasLoggedIn ? "重新登录" : "登录")
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(annasBusy || annasKey.trimmingCharacters(in: .whitespaces).isEmpty)

                Button {
                    AnnasSource.shared.logout()
                    annasKey = ""
                    annasLoggedIn = false
                    annasStatus = "已清除会话"
                    HapticEngine.shared.play(.softTick)
                } label: {
                    Text("清除")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .liquidGlass(cornerRadius: 12, tintOpacity: 0.06)
                }
                .buttonStyle(.plain)
            }

            if let annasStatus {
                Text(annasStatus)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(annasLoggedIn ? .green.opacity(0.85) : .white.opacity(0.55))
            }

            Text("安娜的档案没有公开 API。填密钥可走官方直链；不填则走免费线路，若被 DDoS-Guard 拦住，用底部「网页源」打开站点过一次校验后再试。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .liquidGlass(cornerRadius: 20, tint: accent, tintOpacity: 0.08, borderOpacity: 0.4)
    }

    // MARK: Z-Library

    private var zlibraryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Z-Library")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
                Toggle("", isOn: $onZLibrary)
                    .labelsHidden()
                    .tint(accent)
                    .onChange(of: onZLibrary) { _ in HapticEngine.shared.play(.pillSwitch) }
            }

            TextField("个人域名，例如 z-library.sk", text: $zlDomain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .liquidGlass(cornerRadius: 14, tintOpacity: 0.05)
                .onChange(of: zlDomain) { v in ZLibrarySource.shared.domain = v }

            SecureField("登录 cookie（整段 Cookie 头）", text: $zlCookie)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .liquidGlass(cornerRadius: 14, tintOpacity: 0.05)
                .onChange(of: zlCookie) { v in ZLibrarySource.shared.cookie = v }

            HStack(spacing: 8) {
                Button {
                    Task { await testZLibrary() }
                } label: {
                    HStack(spacing: 6) {
                        if zlBusy { ProgressView().scaleEffect(0.7).tint(.black) }
                        Text("测试")
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(zlBusy || zlDomain.trimmingCharacters(in: .whitespaces).isEmpty)

                Button {
                    ZLibrarySource.shared.domain = ""
                    ZLibrarySource.shared.cookie = ""
                    zlDomain = ""
                    zlCookie = ""
                    zlStatus = "已清除"
                    HapticEngine.shared.play(.softTick)
                } label: {
                    Text("清除")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .liquidGlass(cornerRadius: 12, tintOpacity: 0.06)
                }
                .buttonStyle(.plain)
            }

            if let zlStatus {
                Text(zlStatus)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }

            Text("Z-Library 会拦机房 IP，且没有 API。域名填你自己能打开的那个；cookie 从电脑浏览器登录后 F12 → Network → 任意请求 → 复制整条 Cookie。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .liquidGlass(cornerRadius: 20, tintOpacity: 0.06)
    }

    // MARK: 中文公版

    private var publicDomainCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("中文公版与古籍")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)

            toggleRow(title: "维基文库", subtitle: "公版全文，抓取后合成 TXT", isOn: $onWikisource)
            toggleRow(title: "中国哲学书电子化计划", subtitle: "ctext · 先秦至清的典籍原文", isOn: $onCtext)
        }
        .padding(14)
        .liquidGlass(cornerRadius: 20, tintOpacity: 0.06)
    }

    // MARK: 中文小说

    private var novelCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("中文小说站点")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
                Toggle("", isOn: $onNovel)
                    .labelsHidden()
                    .tint(accent)
                    .onChange(of: onNovel) { _ in HapticEngine.shared.play(.pillSwitch) }
            }

            ForEach(NovelSite.presets) { site in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(site.name)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(.white)
                        Text(site.host)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.42))
                            .lineLimit(1)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { novelSelection.contains(site.id) },
                        set: { on in
                            if on { novelSelection.insert(site.id) } else { novelSelection.remove(site.id) }
                            NovelSiteSource.shared.setEnabled(site.id, on: on)
                            HapticEngine.shared.play(.pillSwitch)
                        }
                    ))
                    .labelsHidden()
                    .tint(accent)
                }
            }

            Text("这些站点多数有 Cloudflare/bot 拦截。第一次用建议先在底部「网页源」里打开对应站点过一次校验，cookie 会被复用；抓取时按章节并发拉取后合成 TXT。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .liquidGlass(cornerRadius: 20, tintOpacity: 0.06)
    }

    // MARK: 规则书源（数据驱动）

    private var webRulesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("扩展书源")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(WebRuleCatalog.all.count) 个")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
            }

            ForEach(WebRuleCatalog.all) { rule in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(rule.name)
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(.white)
                                if rule.needsChinaNetwork {
                                    Text("需国内网络")
                                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                                        .foregroundStyle(.orange.opacity(0.9))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.12), in: Capsule())
                                }
                            }
                            Text(rule.note)
                                .font(.system(size: 10.5, design: .rounded))
                                .foregroundStyle(.white.opacity(0.45))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { ruleEnabled(rule) },
                            set: { on in
                                WebRuleSource.shared.setEnabled(rule, on: on)
                                ruleToggles[rule.id] = on
                                HapticEngine.shared.play(.pillSwitch)
                            }
                        ))
                        .labelsHidden()
                        .tint(accent)
                    }

                    if !rule.cookieKey.isEmpty && ruleEnabled(rule) {
                        TextField("粘贴该站点的 Cookie（被拦时才需要）", text: Binding(
                            get: { ruleCookies[rule.id] ?? WebRuleSource.shared.cookie(rule) },
                            set: { v in
                                ruleCookies[rule.id] = v
                                WebRuleSource.shared.setCookie(rule, v)
                            }
                        ))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .liquidGlass(cornerRadius: 12, tintOpacity: 0.04)
                    }
                }
            }

            Text("这些源靠正则规则解析页面，站点改版会让规则失效。要我加新源，把网址发我即可（只需在 WebRuleCatalog 里加一条）。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .liquidGlass(cornerRadius: 20, tintOpacity: 0.06)
    }

    @MainActor
    private func ruleEnabled(_ rule: WebRule) -> Bool {
        if let v = ruleToggles[rule.id] { return v }
        return WebRuleSource.shared.isEnabled(rule)
    }

    // MARK: 行

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(accent)
                .onChange(of: isOn.wrappedValue) { _ in HapticEngine.shared.play(.pillSwitch) }
        }
    }

    // MARK: 动作

    @MainActor
    private func loginAnnas() async {
        annasBusy = true
        annasStatus = nil
        do {
            _ = try await AnnasSource.shared.login(key: annasKey)
            annasLoggedIn = AnnasSource.shared.hasSession
            annasStatus = "登录成功，已保存会话"
            HapticEngine.shared.play(.downloadComplete)
        } catch {
            annasStatus = error.localizedDescription
            HapticEngine.shared.play(.errorPulse)
        }
        annasBusy = false
    }

    @MainActor
    private func testZLibrary() async {
        zlBusy = true
        zlStatus = nil
        do {
            let result = try await ZLibrarySource.shared.search("the great gatsby")
            zlStatus = "通了，解析到 \(result.count) 条结果"
            HapticEngine.shared.play(.downloadComplete)
        } catch {
            zlStatus = error.localizedDescription
            HapticEngine.shared.play(.errorPulse)
        }
        zlBusy = false
    }
}
