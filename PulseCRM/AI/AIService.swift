import Foundation
import Observation

/// Общий интерфейс ИИ. Есть две реализации: Claude (живой ИИ) и демо-эвристики (без ключа).
protocol AIProvider {
    var isLive: Bool { get }
    func parseCapture(_ text: String, source: CaptureSource, knownContacts: [String]) async throws -> CaptureResult
    func scoreDeal(_ deal: DealContext) async throws -> DealScore
    func draftMessage(_ request: DraftRequest) async throws -> DraftedMessage
    func dailyBrief(_ snapshot: CRMSnapshot) async throws -> DailyBrief
}

@Observable
final class AIService {
    let settings: AppSettings

    /// Последний бриф кэшируется, чтобы не дёргать ИИ при каждом открытии главной.
    var brief: DailyBrief?
    var briefDate: Date?

    init(settings: AppSettings) {
        self.settings = settings
    }

    var isLive: Bool { settings.hasLiveAI }

    var client: ClaudeClient? {
        settings.hasLiveAI ? ClaudeClient(apiKey: settings.trimmedKey, model: settings.model) : nil
    }

    var provider: AIProvider {
        if let client { return ClaudeProvider(client: client) }
        return DemoProvider()
    }

    var statusLabel: String { isLive ? settings.modelName : "Демо-режим" }
}

// MARK: - Claude

struct ClaudeProvider: AIProvider {
    let client: ClaudeClient
    var isLive: Bool { true }

    private var today: String {
        Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "ru_RU")))
    }

    func parseCapture(_ text: String, source: CaptureSource, knownContacts: [String]) async throws -> CaptureResult {
        let system = """
        Ты — ИИ-ассистент CRM отдела продаж в Казахстане. Твоя задача — превратить сырую заметку менеджера \
        в структурированную карточку CRM: контакт, сделка, задачи.

        Правила:
        - Суммы переводи в тенге числом: «2,5 млн» → 2500000, «800 тысяч» → 800000. Если валюта другая — пересчитай примерно и отметь в keyFacts.
        - Если поле не упомянуто, оставь пустую строку (или 0 для суммы). Ничего не выдумывай.
        - Если человек совпадает с кем-то из известных клиентов, используй точное написание имени оттуда.
        - Этап сделки выбирай по смыслу: lead — первый интерес, qualified — подтверждены бюджет/потребность, \
        proposal — отправлено КП, negotiation — обсуждаются условия, won — договорились/оплатили, lost — отказ.
        - Задачи — короткие, конкретные, в повелительном наклонении («Отправить КП до пятницы»). Срок считай от сегодня.
        - Пиши по-русски. Сегодня: \(today).
        """
        let known = knownContacts.isEmpty ? "нет" : knownContacts.prefix(200).joined(separator: "; ")
        let prompt = """
        Тип источника: \(source.label).
        Известные клиенты: \(known)

        <заметка>
        \(text)
        </заметка>
        """
        return try await client.structured(CaptureResult.self, system: system, prompt: prompt, schema: CaptureResult.schema, effort: "low")
    }

    func scoreDeal(_ deal: DealContext) async throws -> DealScore {
        let system = """
        Ты — опытный руководитель отдела продаж и аналитик B2B-сделок в Казахстане и СНГ. \
        Оцени вероятность выигрыша сделки по её истории. Учитывай этап, вовлечённость клиента, паузы в общении, \
        наличие бюджета и ЛПР, сроки, просроченные задачи. Будь конкретным и опирайся на факты из истории, \
        а не на общие слова. Следующее действие — одно, конкретное, выполнимое сегодня или завтра. Пиши по-русски.
        Сегодня: \(today).
        """
        return try await client.structured(DealScore.self, system: system, prompt: deal.asPrompt, schema: DealScore.schema, effort: "medium")
    }

    func draftMessage(_ request: DraftRequest) async throws -> DraftedMessage {
        let channelRules: String
        switch request.channel {
        case .whatsapp, .telegram:
            channelRules = "Это сообщение в мессенджере: 2–5 коротких предложений, без темы письма, можно 1 уместный эмодзи, без подписи-шапки."
        case .email:
            channelRules = "Это деловое письмо: тема письма, приветствие, 1–3 абзаца, подпись с именем отправителя."
        }
        let toneRule: String
        switch request.tone {
        case .friendly: toneRule = "Тон тёплый и дружелюбный, на «Вы»."
        case .formal: toneRule = "Тон официально-деловой."
        case .brief: toneRule = "Максимально коротко и по делу."
        }
        let system = """
        Ты пишешь сообщения клиентам от имени менеджера по продажам. Пиши естественно, как живой человек, \
        без канцелярита и без шаблонных фраз вроде «Надеюсь, у вас всё хорошо». Опирайся на контекст сделки. \
        \(channelRules) \(toneRule) Язык сообщения: \(request.language.promptName).
        """
        let prompt = """
        Получатель: \(request.contactName)\(request.company.isEmpty ? "" : " (\(request.company))")
        Отправитель: \(request.senderName.isEmpty ? "менеджер" : request.senderName)
        Цель сообщения: \(request.goal)

        Контекст:
        \(request.dealContext)
        """
        return try await client.structured(DraftedMessage.self, system: system, prompt: prompt, schema: DraftedMessage.schema, effort: "low")
    }

    func dailyBrief(_ snapshot: CRMSnapshot) async throws -> DailyBrief {
        let system = """
        Ты — персональный ИИ-коуч менеджера по продажам. Составь утренний бриф: что сегодня важнее всего, \
        какие сделки под угрозой, где быстрые деньги. Называй конкретные сделки и клиентов. \
        Без воды, по-русски\(snapshot.userName.isEmpty ? "" : ", обращайся к менеджеру по имени \(snapshot.userName) только в headline").
        """
        return try await client.structured(DailyBrief.self, system: system, prompt: snapshot.asPrompt, schema: DailyBrief.schema, effort: "low")
    }
}
