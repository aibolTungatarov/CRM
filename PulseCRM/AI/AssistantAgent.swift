import Foundation
import Observation
import SwiftData

struct ChatItem: Identifiable, Equatable {
    enum Role { case user, assistant, tool, error }
    let id = UUID()
    var role: Role
    var text: String
}

/// «Спроси CRM»: агент на Claude с инструментами, которые читают и меняют локальную базу.
/// Цикл инструментов крутится на устройстве: модель просит инструмент → мы выполняем → возвращаем результат.
@MainActor
@Observable
final class AssistantAgent {
    var items: [ChatItem] = []
    var isWorking = false

    private var apiMessages: [[String: Any]] = []
    private let maxSteps = 8

    func reset() {
        items = []
        apiMessages = []
    }

    func send(_ text: String, ai: AIService, context: ModelContext) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isWorking else { return }
        items.append(ChatItem(role: .user, text: trimmed))
        isWorking = true
        defer { isWorking = false }

        guard let client = ai.client else {
            await runDemo(trimmed, context: context)
            return
        }

        apiMessages.append(["role": "user", "content": trimmed])
        let tools = CRMTools(context: context)
        do {
            for _ in 0..<maxSteps {
                let response = try await client.createMessage(
                    system: systemPrompt(userName: ai.settings.userName),
                    messages: apiMessages,
                    tools: CRMTools.definitions,
                    effort: "medium"
                )
                // Возвращаем контент ассистента без изменений (включая thinking-блоки).
                apiMessages.append(["role": "assistant", "content": response["content"] ?? [Any]()])

                let text = ClaudeClient.text(of: response).trimmingCharacters(in: .whitespacesAndNewlines)
                let uses = ClaudeClient.toolUses(of: response)

                if response["stop_reason"] as? String == "tool_use", !uses.isEmpty {
                    if !text.isEmpty { items.append(ChatItem(role: .assistant, text: text)) }
                    var results: [[String: Any]] = []
                    for use in uses {
                        let name = use["name"] as? String ?? ""
                        let input = use["input"] as? [String: Any] ?? [:]
                        let id = use["id"] as? String ?? ""
                        items.append(ChatItem(role: .tool, text: CRMTools.label(for: name, input: input)))
                        let (output, isError) = tools.run(name, input: input)
                        var block: [String: Any] = ["type": "tool_result", "tool_use_id": id, "content": output]
                        if isError { block["is_error"] = true }
                        results.append(block)
                    }
                    // Все результаты — одним сообщением пользователя.
                    apiMessages.append(["role": "user", "content": results])
                    continue
                }

                if response["stop_reason"] as? String == "pause_turn" { continue }
                items.append(ChatItem(role: .assistant, text: text.isEmpty ? "Готово." : text))
                return
            }
            items.append(ChatItem(role: .assistant, text: "Я сделал много шагов подряд и остановился. Уточните, пожалуйста, вопрос."))
        } catch {
            items.append(ChatItem(role: .error, text: error.localizedDescription))
            // Откатываем незавершённый ход, чтобы история оставалась корректной.
            if let lastUser = apiMessages.lastIndex(where: { ($0["role"] as? String) == "user" && $0["content"] is String }) {
                apiMessages.removeSubrange(lastUser...)
            }
        }
    }

    private func systemPrompt(userName: String) -> String {
        let today = Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "ru_RU")))
        return """
        Ты — ИИ-ассистент внутри мобильной CRM Pulse. Помогаешь менеджеру по продажам\(userName.isEmpty ? "" : " (\(userName))") \
        разбираться в клиентах, сделках и задачах. У тебя есть инструменты для чтения и изменения базы CRM — \
        всегда опирайся на данные из них, а не на догадки. Если нужно, вызывай несколько инструментов.

        Стиль ответа: по-русски, коротко и по делу, как в мессенджере. Можно **жирный** для ключевых цифр и имён. \
        Суммы — в тенге (₸) с разделителями. Если создал задачу или изменил сделку — явно скажи, что сделал. \
        Сегодня: \(today).
        """
    }

    // MARK: - Демо без ключа

    private func runDemo(_ text: String, context: ModelContext) async {
        try? await Task.sleep(nanoseconds: 600_000_000)
        let tools = CRMTools(context: context)
        let l = text.lowercased()
        let reply: String
        if l.contains("угроз") || l.contains("риск") || l.contains("остыва") || l.contains("внимани") {
            items.append(ChatItem(role: .tool, text: CRMTools.label(for: "list_deals", input: ["only_stale": true])))
            let out = tools.run("list_deals", input: ["stage": "any", "only_stale": true]).0
            reply = "Сделки без контакта 7+ дней:\n\(out)\n\nРекомендую начать с самой крупной."
        } else if l.contains("задач") || l.contains("сегодня") {
            items.append(ChatItem(role: .tool, text: CRMTools.label(for: "list_tasks", input: ["scope": "today"])))
            reply = "Задачи на сегодня:\n" + tools.run("list_tasks", input: ["scope": "today"]).0
        } else {
            items.append(ChatItem(role: .tool, text: CRMTools.label(for: "pipeline_summary", input: [:])))
            reply = tools.run("pipeline_summary", input: [:]).0
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        items.append(ChatItem(role: .assistant, text: reply + "\n\n_Демо-режим: добавьте API-ключ Claude в настройках, чтобы задавать любые вопросы и давать команды._"))
    }
}
