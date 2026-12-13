import Foundation
import SwiftUI

enum AIProviderPreset: String, CaseIterable, Identifiable {
    case deepseek
    case openai
    case kimi
    case qwen
    case siliconflow

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .deepseek: return "DeepSeek"
        case .openai: return "OpenAI"
        case .kimi: return "Kimi"
        case .qwen: return "通义千问"
        case .siliconflow: return "硅基流动"
        }
    }

    var baseURL: String {
        switch self {
        case .deepseek: return "https://api.deepseek.com/v1"
        case .openai: return "https://api.openai.com/v1"
        case .kimi: return "https://api.moonshot.cn/v1"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .siliconflow: return "https://api.siliconflow.cn/v1"
        }
    }

    var defaultModel: String {
        switch self {
        case .deepseek: return "deepseek-chat"
        case .openai: return "gpt-4o-mini"
        case .kimi: return "moonshot-v1-8k"
        case .qwen: return "qwen-plus"
        case .siliconflow: return "Qwen/Qwen2.5-7B-Instruct"
        }
    }
}

struct AIMessage: Identifiable, Equatable {
    let id: UUID
    let role: String // "user" or "assistant"
    var content: String

    init(id: UUID = UUID(), role: String, content: String) {
        self.id = id
        self.role = role
        self.content = content
    }
}

enum AICompanionError: LocalizedError {
    case missingKey
    case invalidEndpoint
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "请先配置 API Key（点击右上角设置图标即可填入 DeepSeek / OpenAI / 通义千问等兼容密钥）。"
        case .invalidEndpoint:
            return "AI 接口地址格式无效。"
        case .serverError(let msg):
            return msg
        }
    }
}

@MainActor
final class AICompanionService: ObservableObject {
    static let shared = AICompanionService()

    @AppStorage("aura_ai_base_url") var baseURL: String = "https://api.deepseek.com/v1"
    @AppStorage("aura_ai_api_key") var apiKey: String = ""
    @AppStorage("aura_ai_model") var model: String = "deepseek-chat"

    private init() {}

    var isConfigured: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func applyPreset(_ preset: AIProviderPreset) {
        baseURL = preset.baseURL
        model = preset.defaultModel
    }

    func streamResponse(
        bookTitle: String,
        chapterTitle: String,
        contextExcerpt: String,
        userPrompt: String,
        history: [AIMessage]
    ) -> AsyncThrowingStream<String, Error> {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let modelName = model.trimmingCharacters(in: .whitespacesAndNewlines)

        return AsyncThrowingStream { continuation in
            Task {
                guard !key.isEmpty else {
                    continuation.finish(throwing: AICompanionError.missingKey)
                    return
                }
                let endpointStr = rawBase.hasSuffix("/chat/completions") ? rawBase : "\(rawBase)/chat/completions"
                guard let url = URL(string: endpointStr) else {
                    continuation.finish(throwing: AICompanionError.invalidEndpoint)
                    return
                }

                let clippedContext = String(contextExcerpt.prefix(5500))
                let systemPrompt = """
                你是 AuraBooks 极简阅读器内置的 AI 伴读助手。请使用清晰、优雅的中文回答用户关于正在阅读书籍的问题。
                当前书籍：《\(bookTitle)》
                当前章节：\(chapterTitle)
                文本片段参考：
                \"\"\"
                \(clippedContext)
                \"\"\"
                要求：紧扣文本内容作答，避免剧透未读章节；若用户要求总结、拆解人物、译文或解析句段，请结构化且简明输出。
                """

                var messagesPayload: [[String: String]] = [
                    ["role": "system", "content": systemPrompt]
                ]
                for msg in history.suffix(8) {
                    messagesPayload.append(["role": msg.role, "content": msg.content])
                }
                messagesPayload.append(["role": "user", "content": userPrompt])

                let bodyDict: [String: Any] = [
                    "model": modelName.isEmpty ? "deepseek-chat" : modelName,
                    "messages": messagesPayload,
                    "stream": true,
                    "temperature": 0.65
                ]

                guard let httpBody = try? JSONSerialization.data(withJSONObject: bodyDict) else {
                    continuation.finish(throwing: AICompanionError.invalidEndpoint)
                    return
                }

                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.timeoutInterval = 45
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = httpBody

                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        var errText = ""
                        for try await line in bytes.lines {
                            errText += line
                            if errText.count > 400 { break }
                        }
                        continuation.finish(throwing: AICompanionError.serverError("接口报错 (\(http.statusCode))：\(errText)"))
                        return
                    }

                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { continue }

                        if trimmed.hasPrefix("data:") {
                            let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
                            if payload == "[DONE]" { break }
                            if let data = payload.data(using: .utf8),
                               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                               let choices = json["choices"] as? [[String: Any]],
                               let delta = choices.first?["delta"] as? [String: Any],
                               let content = delta["content"] as? String {
                                continuation.yield(content)
                            }
                        } else if trimmed.hasPrefix("{"),
                                  let data = trimmed.data(using: .utf8),
                                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                                  let choices = json["choices"] as? [[String: Any]],
                                  let msg = choices.first?["message"] as? [String: Any],
                                  let content = msg["content"] as? String {
                            // Fallback if provider ignores stream=true and returns full JSON
                            continuation.yield(content)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}
