import SwiftUI

struct AICompanionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var ai = AICompanionService.shared
    @ObservedObject private var settings = ReaderSettingsStore.shared

    let bookTitle: String
    let chapterTitle: String
    let contextText: String
    var initialPrompt: String? = nil

    @State private var messages: [AIMessage] = []
    @State private var inputPrompt: String = ""
    @State private var isStreaming: Bool = false
    @State private var showConfigPanel: Bool = false
    @State private var streamTask: Task<Void, Never>?

    private var accent: Color { settings.effectiveAccentColor }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 12) {
                // Header
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(accent)
                        Text("AI 伴读")
                            .font(.system(size: 16, weight: .bold, design: .serif))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showConfigPanel.toggle()
                        }
                        HapticEngine.shared.play(.softTick)
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ai.isConfigured ? .white.opacity(0.8) : accent)
                            .frame(width: 34, height: 34)
                            .liquidGlassCapsule(tintOpacity: 0.08)
                    }
                    Button("关闭") {
                        streamTask?.cancel()
                        dismiss()
                    }
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.leading, 6)
                }
                .padding(.top, 16)

                if showConfigPanel || !ai.isConfigured {
                    configSection
                }

                // Quick action chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        quickChip("本章核心总结", prompt: "请精炼总结本章节的核心情节与关键观点。")
                        quickChip("人物与关系梳理", prompt: "请梳理当前章节涉及的主要人物及其关系脉络。")
                        quickChip("深度文学赏析", prompt: "请从写作手法、隐喻或思想深度角度解读当前内容。")
                        quickChip("白话/中文译注", prompt: "请将当前片段用流畅现代中文进行解释或翻译。")
                    }
                }

                // Chat stream
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if messages.isEmpty {
                                VStack(spacing: 8) {
                                    Text("当前上下文：\(chapterTitle)")
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .foregroundStyle(accent)
                                    Text("点击上方快捷指令或直接输入问题，AI 将结合当前书页内容为你伴读答疑。")
                                        .font(.system(size: 13, design: .rounded))
                                        .foregroundStyle(.white.opacity(0.6))
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 36)
                                .padding(.horizontal, 16)
                                .liquidGlassCard(cornerRadius: 18, tintOpacity: 0.05)
                            } else {
                                ForEach(messages) { msg in
                                    HStack {
                                        if msg.role == "user" { Spacer(minLength: 36) }
                                        Text(msg.content.isEmpty ? "思考中..." : msg.content)
                                            .font(.system(size: 14, design: .rounded))
                                            .lineSpacing(4)
                                            .foregroundStyle(msg.role == "user" ? .black : .white.opacity(0.92))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .background(
                                                msg.role == "user"
                                                    ? AnyShapeStyle(accent)
                                                    : AnyShapeStyle(Color.white.opacity(0.08)),
                                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            )
                                            .textSelection(.enabled)
                                        if msg.role != "user" { Spacer(minLength: 24) }
                                    }
                                    .id(msg.id)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onChange(of: messages.last?.content) { _ in
                        if let lastId = messages.last?.id {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
                    }
                }

                // Input bar
                HStack(spacing: 8) {
                    TextField("针对当前书页提问...", text: $inputPrompt)
                        .font(.system(size: 14, design: .rounded))
                        .foregroundStyle(.white)
                        .tint(accent)
                        .submitLabel(.send)
                        .onSubmit { sendCurrentInput() }

                    Button {
                        if isStreaming {
                            streamTask?.cancel()
                            isStreaming = false
                        } else {
                            sendCurrentInput()
                        }
                    } label: {
                        Image(systemName: isStreaming ? "stop.fill" : "arrow.up.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(accent)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .liquidGlassCapsule(tintOpacity: 0.09)
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 16)
        }
        .onAppear {
            if let initialPrompt, !initialPrompt.isEmpty, messages.isEmpty {
                ask(prompt: initialPrompt)
            }
        }
        .onDisappear {
            streamTask?.cancel()
        }
    }

    private var configSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AIProviderPreset.allCases) { preset in
                        Button(preset.displayName) {
                            ai.applyPreset(preset)
                            HapticEngine.shared.play(.pillSwitch)
                        }
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(ai.baseURL == preset.baseURL ? .black : .white.opacity(0.8))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(ai.baseURL == preset.baseURL ? accent : Color.white.opacity(0.08), in: Capsule())
                    }
                }
            }

            TextField("Base URL (兼容 OpenAI /v1)", text: $ai.baseURL)
                .font(.system(size: 12, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(.white)
                .padding(8)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

            HStack(spacing: 8) {
                SecureField("API Key (sk-...)", text: $ai.apiKey)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                TextField("模型名", text: $ai.model)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(.white)
                    .frame(width: 120)
                    .padding(8)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.06)
    }

    private func quickChip(_ label: String, prompt: String) -> some View {
        Button {
            ask(prompt: prompt)
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .liquidGlassCard(cornerRadius: 16, tintOpacity: 0.07)
        }
        .disabled(isStreaming)
    }

    private func sendCurrentInput() {
        let q = inputPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isStreaming else { return }
        inputPrompt = ""
        ask(prompt: q)
    }

    private func ask(prompt: String) {
        HapticEngine.shared.play(.searchLaunch)
        let priorHistory = messages
        messages.append(AIMessage(role: "user", content: prompt))
        let assistantMsg = AIMessage(role: "assistant", content: "")
        let assistantId = assistantMsg.id
        messages.append(assistantMsg)
        isStreaming = true

        streamTask?.cancel()
        streamTask = Task {
            do {
                let stream = ai.streamResponse(
                    bookTitle: bookTitle,
                    chapterTitle: chapterTitle,
                    contextExcerpt: contextText,
                    userPrompt: prompt,
                    history: priorHistory
                )
                for try await delta in stream {
                    if let idx = messages.firstIndex(where: { $0.id == assistantId }) {
                        messages[idx].content += delta
                    }
                }
                HapticEngine.shared.play(.downloadComplete)
            } catch {
                if let idx = messages.firstIndex(where: { $0.id == assistantId }) {
                    messages[idx].content = "⚠️ \(error.localizedDescription)"
                }
                HapticEngine.shared.play(.errorPulse)
            }
            isStreaming = false
        }
    }
}
