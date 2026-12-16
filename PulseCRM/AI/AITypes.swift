import Foundation

// MARK: - Входные данные для ИИ (снимки, не зависящие от SwiftData)

enum CaptureSource: String {
    case voice, text, businessCard

    var label: String {
        switch self {
        case .voice: "расшифровка голосовой заметки менеджера после встречи или звонка"
        case .text: "текстовая заметка менеджера"
        case .businessCard: "текст, распознанный с визитной карточки (OCR, возможны ошибки)"
        }
    }
}

struct DealContext {
    var title: String
    var amount: Double
    var stage: String
    var daysInStage: Int
    var daysSinceActivity: Int
    var createdDaysAgo: Int
    var expectedCloseInDays: Int?
    var contactName: String
    var company: String
    var source: String
    var history: [String]
    var openTasks: [String]
    var overdueTasks: Int

    var asPrompt: String {
        var lines = [
            "Сделка: \(title)",
            "Сумма: \(Formatters.money(amount))",
            "Этап: \(stage) (на этапе \(daysInStage) дн.)",
            "Создана: \(createdDaysAgo) дн. назад; источник: \(source.isEmpty ? "—" : source)",
            "Последний контакт: \(daysSinceActivity) дн. назад",
            "Клиент: \(contactName)\(company.isEmpty ? "" : ", \(company)")",
        ]
        if let close = expectedCloseInDays { lines.append("Ожидаемое закрытие: через \(close) дн.") }
        lines.append("Открытые задачи: \(openTasks.isEmpty ? "нет" : openTasks.joined(separator: "; ")) (просрочено: \(overdueTasks))")
        lines.append("История (новые сверху):")
        lines.append(contentsOf: history.map { "- \($0)" })
        return lines.joined(separator: "\n")
    }
}

enum MessageChannel: String, CaseIterable, Identifiable {
    case whatsapp, telegram, email
    var id: String { rawValue }
    var title: String {
        switch self {
        case .whatsapp: "WhatsApp"
        case .telegram: "Telegram"
        case .email: "Email"
        }
    }
    var icon: String {
        switch self {
        case .whatsapp: "message.fill"
        case .telegram: "paperplane.fill"
        case .email: "envelope.fill"
        }
    }
}

enum MessageTone: String, CaseIterable, Identifiable {
    case friendly, formal, brief
    var id: String { rawValue }
    var title: String {
        switch self {
        case .friendly: "Дружелюбно"
        case .formal: "Официально"
        case .brief: "Коротко"
        }
    }
}

enum MessageLanguage: String, CaseIterable, Identifiable {
    case ru, kk, en
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ru: "Русский"
        case .kk: "Қазақша"
        case .en: "English"
        }
    }
    var promptName: String {
        switch self {
        case .ru: "русском"
        case .kk: "казахском (кириллица)"
        case .en: "английском"
        }
    }
}

struct DraftRequest {
    var contactName: String
    var company: String
    var dealContext: String
    var goal: String
    var channel: MessageChannel
    var tone: MessageTone
    var language: MessageLanguage
    var senderName: String
}

struct CRMSnapshot {
    var userName: String
    var today: String
    var openDeals: [String]
    var staleDeals: [String]
    var tasksToday: [String]
    var overdueTasks: [String]
    var pipelineTotal: Double
    var weightedForecast: Double
    var wonThisMonth: Double

    var asPrompt: String {
        """
        Сегодня: \(today)
        Воронка (открытые сделки): \(Formatters.money(pipelineTotal)); взвешенный прогноз: \(Formatters.money(weightedForecast))
        Выиграно за 30 дней: \(Formatters.money(wonThisMonth))

        Открытые сделки:
        \(openDeals.map { "- \($0)" }.joined(separator: "\n"))

        Сделки без контакта 7+ дней:
        \(staleDeals.isEmpty ? "нет" : staleDeals.map { "- \($0)" }.joined(separator: "\n"))

        Задачи на сегодня:
        \(tasksToday.isEmpty ? "нет" : tasksToday.map { "- \($0)" }.joined(separator: "\n"))

        Просроченные задачи:
        \(overdueTasks.isEmpty ? "нет" : overdueTasks.map { "- \($0)" }.joined(separator: "\n"))
        """
    }
}

// MARK: - Результаты ИИ (структурированный вывод)

struct CaptureResult: Codable, Equatable {
    struct Person: Codable, Equatable {
        var name: String
        var company: String
        var role: String
        var phone: String
        var email: String
    }

    struct DealDraft: Codable, Equatable {
        var title: String
        var amount: Double
        var stage: String
    }

    struct TaskDraft: Codable, Equatable, Hashable {
        var title: String
        var dueInDays: Int
    }

    var contact: Person
    var hasDeal: Bool
    var deal: DealDraft
    var summary: String
    var tasks: [TaskDraft]
    var sentiment: String
    var keyFacts: [String]

    static let schema: [String: Any] = JS.obj([
        "contact": JS.obj([
            "name": JS.str("Имя и фамилия человека. Пусто, если не упомянут."),
            "company": JS.str("Компания клиента"),
            "role": JS.str("Должность"),
            "phone": JS.str("Телефон в формате +7 XXX XXX XX XX"),
            "email": JS.str("Email"),
        ]),
        "hasDeal": JS.bool("Есть ли в заметке потенциальная или текущая сделка"),
        "deal": JS.obj([
            "title": JS.str("Короткое название сделки: что продаём"),
            "amount": JS.num("Сумма в тенге числом. 0, если не названа"),
            "stage": JS.str("Этап воронки", values: DealStage.allCases.map(\.rawValue)),
        ]),
        "summary": JS.str("Резюме встречи в 1–2 предложениях"),
        "tasks": JS.arr(JS.obj([
            "title": JS.str("Задача в повелительном наклонении"),
            "dueInDays": JS.int("Через сколько дней срок, 0 = сегодня"),
        ]), "Следующие шаги для менеджера"),
        "sentiment": JS.str("Настрой клиента", values: ["positive", "neutral", "negative"]),
        "keyFacts": JS.arr(JS.str(), "Важные факты: бюджет, сроки, ЛПР, боли, конкуренты"),
    ])
}

struct DealScore: Codable, Equatable {
    var winProbability: Int
    var momentum: String
    var rationale: String
    var risks: [String]
    var nextBestAction: String

    static let schema: [String: Any] = JS.obj([
        "winProbability": JS.int("Вероятность выигрыша сделки от 0 до 100"),
        "momentum": JS.str("Динамика сделки", values: ["rising", "stable", "falling"]),
        "rationale": JS.str("Почему такая оценка — 1–2 предложения с конкретикой из истории"),
        "risks": JS.arr(JS.str(), "До 3 главных рисков, коротко"),
        "nextBestAction": JS.str("Одно конкретное следующее действие менеджера с формулировкой и сроком"),
    ])
}

struct DraftedMessage: Codable, Equatable {
    var subject: String
    var message: String

    static let schema: [String: Any] = JS.obj([
        "subject": JS.str("Тема письма (для мессенджеров — пусто)"),
        "message": JS.str("Готовый текст сообщения"),
    ])
}

struct DailyBrief: Codable, Equatable {
    struct Insight: Codable, Equatable, Hashable {
        var kind: String
        var title: String
        var detail: String
    }

    var headline: String
    var insights: [Insight]

    static let schema: [String: Any] = JS.obj([
        "headline": JS.str("Одна мотивирующая фраза-итог дня, до 90 символов"),
        "insights": JS.arr(JS.obj([
            "kind": JS.str("Тип", values: ["risk", "opportunity", "task"]),
            "title": JS.str("Короткий заголовок до 50 символов"),
            "detail": JS.str("Что сделать и почему, 1 предложение"),
        ]), "3–4 главных пункта на сегодня"),
    ])
}

// MARK: - Мини-построитель JSON Schema

enum JS {
    static func obj(_ properties: [String: [String: Any]]) -> [String: Any] {
        [
            "type": "object",
            "properties": properties,
            "required": properties.keys.sorted(),
            "additionalProperties": false,
        ]
    }

    static func str(_ description: String? = nil, values: [String]? = nil) -> [String: Any] {
        var s: [String: Any] = ["type": "string"]
        if let description { s["description"] = description }
        if let values { s["enum"] = values }
        return s
    }

    static func num(_ description: String) -> [String: Any] { ["type": "number", "description": description] }
    static func int(_ description: String) -> [String: Any] { ["type": "integer", "description": description] }
    static func bool(_ description: String) -> [String: Any] { ["type": "boolean", "description": description] }

    static func arr(_ items: [String: Any], _ description: String? = nil) -> [String: Any] {
        var s: [String: Any] = ["type": "array", "items": items]
        if let description { s["description"] = description }
        return s
    }
}
