import Foundation

/// Офлайн-«ИИ» на эвристиках: приложение полностью работает и без API-ключа,
/// что удобно для демонстрации клиентам и на симуляторе.
struct DemoProvider: AIProvider {
    var isLive: Bool { false }

    private func pause() async {
        try? await Task.sleep(nanoseconds: 900_000_000)
    }

    // MARK: Захват заметки

    func parseCapture(_ text: String, source: CaptureSource, knownContacts: [String]) async throws -> CaptureResult {
        await pause()
        let lower = text.lowercased()

        // Контакт: сначала ищем среди известных, потом — два слова с заглавной буквы подряд.
        var name = knownContacts.first { known in
            let first = known.split(separator: " ").first.map { String($0).lowercased() } ?? ""
            return !first.isEmpty && lower.contains(first.prefix(max(3, first.count - 2)))
        } ?? ""
        if name.isEmpty { name = Self.firstCapitalizedPair(in: text) ?? "" }

        let company = Self.match(text, #"(?:ТОО|ИП|АО|компани[яиюей])\s*[«"]?([^»",.\n]+)[»"]?"#) ?? ""
        let phone = Self.match(text, #"(\+?[78][\s\-(]*\d{3}[\s\-)]*\d{3}[\s\-]*\d{2}[\s\-]*\d{2})"#) ?? ""
        let email = Self.match(text, #"([A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,})"#) ?? ""
        let amount = Self.amount(in: lower)

        let stage: DealStage
        if lower.contains("подписал") || lower.contains("оплатил") || lower.contains("договорились") { stage = .won }
        else if lower.contains("отказ") || lower.contains("не интересно") { stage = .lost }
        else if lower.contains("скидк") || lower.contains("договор") || lower.contains("условия") { stage = .negotiation }
        else if lower.contains("кп") || lower.contains("коммерческ") || lower.contains("предложени") { stage = .proposal }
        else if amount > 0 || lower.contains("бюджет") { stage = .qualified }
        else { stage = .lead }

        let sentences = text
            .replacingOccurrences(of: "\n", with: ". ")
            .split(whereSeparator: { ".!?".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        let verbs = ["отправ", "позвон", "подготов", "встрет", "напомн", "соглас", "назнач", "выслат", "прислать", "сдела", "уточн", "провести"]
        var tasks: [CaptureResult.TaskDraft] = sentences.compactMap { s in
            let l = s.lowercased()
            guard verbs.contains(where: { l.contains($0) }) else { return nil }
            let due = l.contains("завтра") ? 1 : (l.contains("сегодня") ? 0 : (l.contains("недел") ? 7 : 2))
            return .init(title: Self.capitalized(s), dueInDays: due)
        }
        if tasks.isEmpty {
            tasks = [.init(title: "Связаться с клиентом и зафиксировать следующий шаг", dueInDays: 1)]
        }

        let positive = ["понравил", "интерес", "готов", "соглас", "отлично", "супер"]
        let negative = ["дорого", "сомнева", "отказ", "не устраивает", "конкурент"]
        let sentiment = negative.contains(where: { lower.contains($0) }) ? "negative" : (positive.contains(where: { lower.contains($0) }) ? "positive" : "neutral")

        var facts: [String] = []
        if amount > 0 { facts.append("Бюджет: \(Formatters.money(amount))") }
        if lower.contains("конкурент") { facts.append("Упоминаются конкуренты") }
        if lower.contains("срок") || lower.contains("до конца") { facts.append("Есть ограничение по срокам") }

        let topic = sentences.first ?? "Новая сделка"
        return CaptureResult(
            contact: .init(name: name, company: company.trimmingCharacters(in: .whitespaces), role: "", phone: phone, email: email),
            hasDeal: source != .businessCard,
            deal: .init(title: String(Self.capitalized(topic).prefix(60)), amount: amount, stage: stage.rawValue),
            summary: sentences.prefix(2).joined(separator: ". "),
            tasks: Array(tasks.prefix(4)),
            sentiment: sentiment,
            keyFacts: facts
        )
    }

    // MARK: Оценка сделки

    func scoreDeal(_ deal: DealContext) async throws -> DealScore {
        await pause()
        let stage = DealStage.allCases.first { $0.title == deal.stage } ?? .lead
        var score = Double(stage.baseProbability)
        var risks: [String] = []

        if deal.daysSinceActivity > 10 { score -= 20; risks.append("Нет контакта \(deal.daysSinceActivity) дн. — сделка остывает") }
        else if deal.daysSinceActivity > 5 { score -= 8; risks.append("Пауза в коммуникации \(deal.daysSinceActivity) дн.") }
        else { score += 8 }
        if deal.overdueTasks > 0 { score -= 10; risks.append("Просроченные задачи: \(deal.overdueTasks)") }
        if deal.daysInStage > 21 { score -= 7; risks.append("Сделка застряла на этапе «\(deal.stage)»") }
        if deal.history.count >= 4 { score += 6 }
        if let close = deal.expectedCloseInDays, close < 0 { score -= 5; risks.append("Сорван ожидаемый срок закрытия") }

        let p = Int(max(3, min(95, score)))
        let momentum = deal.daysSinceActivity <= 3 ? "rising" : (deal.daysSinceActivity > 9 ? "falling" : "stable")
        let next: String
        switch stage {
        case .lead: next = "Позвонить \(deal.contactName) сегодня и выяснить бюджет, сроки и ЛПР."
        case .qualified: next = "Подготовить и отправить КП до конца недели."
        case .proposal: next = "Созвониться с \(deal.contactName) и собрать обратную связь по КП."
        case .negotiation: next = "Предложить финальные условия и назначить дату подписания."
        default: next = "Попросить у клиента отзыв и рекомендацию."
        }
        return DealScore(
            winProbability: p,
            momentum: momentum,
            rationale: "Этап «\(deal.stage)», последний контакт \(deal.daysSinceActivity) дн. назад, событий в истории: \(deal.history.count). (Демо-оценка — подключите Claude для точного анализа.)",
            risks: Array(risks.prefix(3)),
            nextBestAction: next
        )
    }

    // MARK: Сообщения

    func draftMessage(_ request: DraftRequest) async throws -> DraftedMessage {
        await pause()
        let firstName = request.contactName.split(separator: " ").first.map(String.init) ?? request.contactName
        let signature = request.senderName.isEmpty ? "" : "\n\n\(request.senderName)"
        let body: String
        switch request.language {
        case .kk:
            body = "Сәлеметсіз бе, \(firstName)! \(request.goal). Сізге ыңғайлы уақытты жазып жіберсеңіз, қуанышты боламын."
        case .en:
            body = "Hi \(firstName)! Following up regarding: \(request.goal.lowercased()). Let me know a convenient time to talk."
        case .ru:
            switch request.tone {
            case .brief: body = "\(firstName), добрый день! \(request.goal). Когда удобно созвониться?"
            case .formal: body = "Здравствуйте, \(firstName)!\n\nПишу по поводу: \(request.goal.lowercased()). Буду признателен за обратную связь и удобное время для обсуждения."
            case .friendly: body = "\(firstName), здравствуйте! 👋 \(request.goal). Подскажите, когда Вам удобно коротко созвониться?"
            }
        }
        let subject = request.channel == .email ? request.goal : ""
        return DraftedMessage(subject: subject, message: body + (request.channel == .email ? signature : ""))
    }

    // MARK: Бриф

    func dailyBrief(_ snapshot: CRMSnapshot) async throws -> DailyBrief {
        await pause()
        var insights: [DailyBrief.Insight] = []
        if let stale = snapshot.staleDeals.first {
            insights.append(.init(kind: "risk", title: "Сделка остывает", detail: "\(stale) — напомните о себе сегодня."))
        }
        if let task = snapshot.overdueTasks.first {
            insights.append(.init(kind: "task", title: "Просрочено", detail: task))
        }
        if let deal = snapshot.openDeals.first {
            insights.append(.init(kind: "opportunity", title: "Главная возможность", detail: deal))
        }
        if let task = snapshot.tasksToday.first {
            insights.append(.init(kind: "task", title: "Задача дня", detail: task))
        }
        let greeting = snapshot.userName.isEmpty ? "Сегодня" : "\(snapshot.userName), сегодня"
        return DailyBrief(
            headline: "\(greeting) в работе \(Formatters.money(snapshot.pipelineTotal, compact: true)) — фокус на переговорах",
            insights: Array(insights.prefix(4))
        )
    }

    // MARK: Помощники

    private static func match(_ text: String, _ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, range: range), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r]).trimmingCharacters(in: .whitespaces)
    }

    private static func firstCapitalizedPair(in text: String) -> String? {
        let words = text.split(whereSeparator: { $0.isWhitespace || ",.!?:;".contains($0) }).map(String.init)
        let stop: Set<String> = ["Встретился", "Встретилась", "Сегодня", "Завтра", "Был", "Была", "Созвонились", "Клиент", "Компания", "ТОО", "Хотят", "Нужно"]
        for i in 0..<max(0, words.count - 1) {
            let a = words[i], b = words[i + 1]
            if let fa = a.first, let fb = b.first, fa.isUppercase, fb.isUppercase,
               a.count > 2, b.count > 2, !stop.contains(a), !stop.contains(b),
               a.allSatisfy({ $0.isLetter }), b.allSatisfy({ $0.isLetter }) {
                return "\(nominative(a)) \(nominative(b))"
            }
        }
        return nil
    }

    /// Грубо приводит имя из творительного/родительного падежа к именительному: «Ерболом Сапаровым» → «Ербол Сапаров».
    private static func nominative(_ word: String) -> String {
        let rules: [(String, String)] = [("овым", "ов"), ("евым", "ев"), ("иным", "ин"), ("овой", "ова"), ("евой", "ева"), ("иной", "ина")]
        for (suffix, replacement) in rules where word.hasSuffix(suffix) && word.count > suffix.count + 2 {
            return String(word.dropLast(suffix.count)) + replacement
        }
        if word.hasSuffix("ом") && word.count > 4 { return String(word.dropLast(2)) }
        return word
    }

    static func amount(in lower: String) -> Double {
        let pattern = #"(\d+(?:[.,]\d+)?)\s*(млн|миллион\w*|млрд|тыс\w*|k|к)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return 0 }
        let range = NSRange(lower.startIndex..., in: lower)
        var best: Double = 0
        for m in regex.matches(in: lower, range: range) {
            guard let r = Range(m.range(at: 1), in: lower) else { continue }
            var value = Double(lower[r].replacingOccurrences(of: ",", with: ".")) ?? 0
            if let ur = Range(m.range(at: 2), in: lower) {
                let unit = lower[ur]
                if unit.hasPrefix("млрд") { value *= 1_000_000_000 }
                else if unit.hasPrefix("млн") || unit.hasPrefix("миллион") { value *= 1_000_000 }
                else { value *= 1_000 }
            }
            best = max(best, value)
        }
        return best >= 10_000 ? best : 0
    }

    private static func capitalized(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.uppercased() + s.dropFirst()
    }
}
