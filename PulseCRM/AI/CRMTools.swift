import Foundation
import SwiftData

/// Инструменты, которые ИИ-ассистент может вызывать над локальной базой SwiftData.
@MainActor
struct CRMTools {
    let context: ModelContext

    static var definitions: [[String: Any]] {
        let stageValues = ["any"] + DealStage.allCases.map(\.rawValue)
        return [
            tool("search_contacts",
                 "Ищет клиентов по имени, компании, телефону или email. Возвращает контакты с их сделками.",
                 JS.obj(["query": JS.str("Строка поиска")])),
            tool("list_deals",
                 "Список сделок с суммой, этапом, вероятностью и днями без контакта. Можно фильтровать по этапу и по «остывшим» сделкам (7+ дней без контакта).",
                 JS.obj([
                    "stage": JS.str("Этап или any", values: stageValues),
                    "only_stale": JS.bool("Только сделки без контакта 7+ дней"),
                 ])),
            tool("get_deal",
                 "Полная информация о сделке: история, задачи, ИИ-оценка. Ищет по части названия сделки или имени клиента.",
                 JS.obj(["query": JS.str("Часть названия сделки или имя клиента")])),
            tool("pipeline_summary",
                 "Сводка по воронке: суммы и количество по этапам, взвешенный прогноз, выручка за 30 дней, конверсия.",
                 JS.obj([:])),
            tool("list_tasks",
                 "Задачи менеджера.",
                 JS.obj(["scope": JS.str("Какие задачи", values: ["today", "overdue", "upcoming", "all_open"])])),
            tool("create_task",
                 "Создаёт задачу. Привязывает к клиенту и/или сделке, если они найдены по имени.",
                 JS.obj([
                    "title": JS.str("Текст задачи в повелительном наклонении"),
                    "due_in_days": JS.int("Через сколько дней срок; 0 = сегодня"),
                    "contact_name": JS.str("Имя клиента или пустая строка"),
                    "deal_query": JS.str("Часть названия сделки или пустая строка"),
                 ])),
            tool("move_deal",
                 "Переводит сделку на другой этап воронки.",
                 JS.obj([
                    "deal_query": JS.str("Часть названия сделки или имя клиента"),
                    "stage": JS.str("Новый этап", values: DealStage.allCases.map(\.rawValue)),
                 ])),
        ]
    }

    private static func tool(_ name: String, _ description: String, _ schema: [String: Any]) -> [String: Any] {
        ["name": name, "description": description, "input_schema": schema, "strict": true]
    }

    static func label(for name: String, input: [String: Any]) -> String {
        switch name {
        case "search_contacts": return "Ищу клиентов: «\(input["query"] as? String ?? "")»"
        case "list_deals": return (input["only_stale"] as? Bool ?? false) ? "Проверяю остывающие сделки" : "Смотрю сделки"
        case "get_deal": return "Открываю сделку «\(input["query"] as? String ?? "")»"
        case "pipeline_summary": return "Считаю воронку"
        case "list_tasks": return "Смотрю задачи"
        case "create_task": return "Создаю задачу: \(input["title"] as? String ?? "")"
        case "move_deal": return "Меняю этап сделки"
        default: return name
        }
    }

    // MARK: - Выполнение

    func run(_ name: String, input: [String: Any]) -> (String, Bool) {
        switch name {
        case "search_contacts": return (searchContacts(input["query"] as? String ?? ""), false)
        case "list_deals": return (listDeals(stage: input["stage"] as? String ?? "any", onlyStale: input["only_stale"] as? Bool ?? false), false)
        case "get_deal": return getDeal(input["query"] as? String ?? "")
        case "pipeline_summary": return (pipelineSummary(), false)
        case "list_tasks": return (listTasks(scope: input["scope"] as? String ?? "today"), false)
        case "create_task": return createTask(input)
        case "move_deal": return moveDeal(input)
        default: return ("Неизвестный инструмент \(name)", true)
        }
    }

    private var contacts: [Contact] { (try? context.fetch(FetchDescriptor<Contact>(sortBy: [SortDescriptor(\.name)]))) ?? [] }
    private var deals: [Deal] { (try? context.fetch(FetchDescriptor<Deal>())) ?? [] }
    private var tasks: [TaskItem] { (try? context.fetch(FetchDescriptor<TaskItem>())) ?? [] }

    private func dealLine(_ d: Deal) -> String {
        "• \(d.title) — \(Formatters.money(d.amount)), \(d.stage.title), вероятность \(d.probability)%, клиент: \(d.contact?.name ?? "—"), без контакта \(d.daysSinceActivity) дн."
    }

    private func findDeal(_ query: String) -> Deal? {
        let q = query.lowercased()
        guard !q.isEmpty else { return nil }
        return deals.first { $0.title.lowercased().contains(q) }
            ?? deals.filter { $0.stage.isOpen }.first { ($0.contact?.name.lowercased().contains(q) ?? false) || ($0.contact?.company.lowercased().contains(q) ?? false) }
            ?? deals.first { ($0.contact?.name.lowercased().contains(q) ?? false) }
    }

    private func findContact(_ query: String) -> Contact? {
        let q = query.lowercased()
        guard !q.isEmpty else { return nil }
        return contacts.first { $0.name.lowercased().contains(q) }
            ?? contacts.first { c in q.split(separator: " ").contains { c.name.lowercased().contains($0) } }
    }

    private func searchContacts(_ query: String) -> String {
        let q = query.lowercased()
        let found = contacts.filter {
            q.isEmpty || $0.name.lowercased().contains(q) || $0.company.lowercased().contains(q) || $0.phone.contains(q) || $0.email.lowercased().contains(q)
        }
        guard !found.isEmpty else { return "Ничего не найдено" }
        return found.prefix(15).map { c in
            let deals = c.deals.map { "\($0.title) (\($0.stage.title), \(Formatters.money($0.amount)))" }.joined(separator: "; ")
            return "• \(c.name), \(c.subtitle). Тел: \(c.phone). Email: \(c.email). Сделки: \(deals.isEmpty ? "нет" : deals)"
        }.joined(separator: "\n")
    }

    private func listDeals(stage: String, onlyStale: Bool) -> String {
        var list = deals
        if let s = DealStage(rawValue: stage) { list = list.filter { $0.stage == s } } else { list = list.filter { $0.stage.isOpen } }
        if onlyStale { list = list.filter(\.isStale) }
        list.sort { $0.amount > $1.amount }
        return list.isEmpty ? "Сделок нет" : list.prefix(25).map(dealLine).joined(separator: "\n")
    }

    private func getDeal(_ query: String) -> (String, Bool) {
        guard let d = findDeal(query) else { return ("Сделка по запросу «\(query)» не найдена", true) }
        var text = d.aiContext().asPrompt
        if let score = d.aiScore {
            text += "\nИИ-оценка: \(score)%. \(d.aiRationale)\nСледующий шаг: \(d.aiNextAction)"
        }
        return (text, false)
    }

    private func pipelineSummary() -> String {
        let all = deals
        var lines: [String] = []
        for s in DealStage.openStages {
            let ds = all.filter { $0.stage == s }
            lines.append("• \(s.title): \(ds.count) шт., \(Formatters.money(ds.reduce(0) { $0 + $1.amount }))")
        }
        let open = all.filter { $0.stage.isOpen }
        let monthAgo = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
        let won30 = all.filter { $0.stage == .won && ($0.closedAt ?? .distantPast) >= monthAgo }
        let closed = all.filter { !$0.stage.isOpen }
        let winRate = closed.isEmpty ? 0 : Int(Double(closed.filter { $0.stage == .won }.count) / Double(closed.count) * 100)
        lines.append("Всего в воронке: \(Formatters.money(open.reduce(0) { $0 + $1.amount })) (\(open.count) сделок)")
        lines.append("Взвешенный прогноз: \(Formatters.money(open.reduce(0) { $0 + $1.weightedAmount }))")
        lines.append("Выиграно за 30 дней: \(Formatters.money(won30.reduce(0) { $0 + $1.amount })) (\(won30.count) сделок)")
        lines.append("Конверсия закрытых сделок: \(winRate)%")
        lines.append("Остывающих сделок: \(open.filter(\.isStale).count)")
        return lines.joined(separator: "\n")
    }

    private func listTasks(scope: String) -> String {
        let cal = Calendar.current
        var list = tasks.filter { !$0.isDone }
        switch scope {
        case "today": list = list.filter { $0.isDueToday || $0.isOverdue }
        case "overdue": list = list.filter(\.isOverdue)
        case "upcoming": list = list.filter { ($0.due ?? .distantFuture) > cal.startOfDay(for: .now).addingTimeInterval(86_400) }
        default: break
        }
        list.sort { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        guard !list.isEmpty else { return "Задач нет" }
        return list.prefix(30).map { t in
            let due = t.due.map { Formatters.relativeDay($0) } ?? "без срока"
            let who = t.contact?.name ?? t.deal?.contact?.name ?? ""
            return "• \(t.title) — \(due)\(t.isOverdue ? " (просрочено)" : "")\(who.isEmpty ? "" : ", \(who)")"
        }.joined(separator: "\n")
    }

    private func createTask(_ input: [String: Any]) -> (String, Bool) {
        let title = (input["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return ("Пустой текст задачи", true) }
        let days = input["due_in_days"] as? Int ?? 0
        let due = Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: .now))?.addingTimeInterval(12 * 3600)
        let deal = findDeal(input["deal_query"] as? String ?? "")
        let contact = findContact(input["contact_name"] as? String ?? "") ?? deal?.contact
        let task = TaskItem(title: title, due: due, isAIGenerated: true, contact: contact, deal: deal)
        context.insert(task)
        try? context.save()
        return ("Задача создана: «\(title)», срок \(due.map { Formatters.relativeDay($0) } ?? "—")\(contact.map { ", клиент \($0.name)" } ?? "")\(deal.map { ", сделка \($0.title)" } ?? "")", false)
    }

    private func moveDeal(_ input: [String: Any]) -> (String, Bool) {
        guard let deal = findDeal(input["deal_query"] as? String ?? "") else { return ("Сделка не найдена", true) }
        guard let stage = DealStage(rawValue: input["stage"] as? String ?? "") else { return ("Неизвестный этап", true) }
        let old = deal.stage
        deal.move(to: stage, in: context)
        try? context.save()
        return ("Сделка «\(deal.title)» перенесена: \(old.title) → \(stage.title)", false)
    }
}

extension Deal {
    func aiContext() -> DealContext {
        let cal = Calendar.current
        let history = activities.sorted { $0.date > $1.date }.prefix(15).map { a in
            "\(Formatters.shortDate(a.date)) · \(a.kind.title): \(a.title)\(a.body.isEmpty ? "" : " — \(a.body)")"
        }
        return DealContext(
            title: title,
            amount: amount,
            stage: stage.title,
            daysInStage: daysInStage,
            daysSinceActivity: daysSinceActivity,
            createdDaysAgo: cal.dateComponents([.day], from: createdAt, to: .now).day ?? 0,
            expectedCloseInDays: expectedClose.map { cal.dateComponents([.day], from: .now, to: $0).day ?? 0 },
            contactName: contact?.name ?? "—",
            company: contact?.company ?? "",
            source: source,
            history: Array(history),
            openTasks: openTasks.map { t in t.title + (t.due.map { " (до \(Formatters.shortDate($0)))" } ?? "") },
            overdueTasks: openTasks.filter(\.isOverdue).count
        )
    }
}
