import Foundation

struct AIError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Тонкий клиент Claude Messages API поверх URLSession (у Swift нет официального SDK).
///
/// Ответы держим как `[String: Any]`, чтобы блоки контента (включая блоки `thinking`)
/// возвращались в историю диалога без изменений — это важно для цикла инструментов.
struct ClaudeClient {
    let apiKey: String
    let model: String

    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2026-10-21"
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    /// Серверный fallback при отказе модели доступен для Opus 5.5 и Sonnet 5.5.
    private var supportsFallback: Bool {
        model == "claude-opus-5-5" || model == "claude-sonnet-5-5"
    }

    func createMessage(
        system: String,
        messages: [[String: Any]],
        tools: [[String: Any]]? = nil,
        schema: [String: Any]? = nil,
        effort: String = "low",
        maxTokens: Int = 16000
    ) async throws -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": system,
            "messages": messages,
            "thinking": ["type": "adaptive"],
        ]
        var outputConfig: [String: Any] = ["effort": effort]
        if let schema {
            outputConfig["format"] = ["type": "json_schema", "schema": schema]
        }
        body["output_config"] = outputConfig
        if let tools { body["tools"] = tools }
        if supportsFallback { body["fallbacks"] = "default" }

        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if supportsFallback { request.setValue(Self.fallbackBeta, forHTTPHeaderField: "anthropic-beta") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            throw AIError("Нет соединения с Claude: \(error.localizedDescription)")
        }
        let (data, response) = result

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]

        guard (200..<300).contains(status) else {
            let apiMessage = (json["error"] as? [String: Any])?["message"] as? String
            switch status {
            case 401: throw AIError("Неверный API-ключ. Проверьте его в настройках.")
            case 429: throw AIError("Слишком много запросов. Попробуйте через минуту.")
            case 529: throw AIError("Claude сейчас перегружен. Попробуйте позже.")
            default: throw AIError(apiMessage ?? "Ошибка API (HTTP \(status))")
            }
        }

        if json["stop_reason"] as? String == "refusal" {
            throw AIError("Модель отказалась отвечать на этот запрос.")
        }
        return json
    }

    /// Запрос со структурированным JSON-ответом, декодируемым в `T`.
    func structured<T: Decodable>(
        _ type: T.Type,
        system: String,
        prompt: String,
        schema: [String: Any],
        effort: String = "low"
    ) async throws -> T {
        let response = try await createMessage(
            system: system,
            messages: [["role": "user", "content": prompt]],
            schema: schema,
            effort: effort
        )
        if response["stop_reason"] as? String == "max_tokens" {
            throw AIError("Ответ получился слишком длинным. Попробуйте ещё раз.")
        }
        let text = Self.text(of: response)
        guard let data = text.data(using: .utf8) else { throw AIError("Пустой ответ модели") }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AIError("Не удалось разобрать ответ модели")
        }
    }

    static func text(of response: [String: Any]) -> String {
        let blocks = response["content"] as? [[String: Any]] ?? []
        return blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
    }

    static func toolUses(of response: [String: Any]) -> [[String: Any]] {
        let blocks = response["content"] as? [[String: Any]] ?? []
        return blocks.filter { $0["type"] as? String == "tool_use" }
    }
}
