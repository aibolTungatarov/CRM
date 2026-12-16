import Foundation
import SwiftData

/// Реалистичные демо-данные, чтобы приложение «оживало» с первого запуска.
enum SeedData {
    private static let seededKey = "pulse.seeded.v1"

    @MainActor
    static func seedIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<Contact>())) ?? 0
        guard count == 0, !UserDefaults.standard.bool(forKey: seededKey) else { return }
        populate(context)
        UserDefaults.standard.set(true, forKey: seededKey)
    }

    @MainActor
    static func reset(_ context: ModelContext) {
        try? context.delete(model: Activity.self)
        try? context.delete(model: TaskItem.self)
        try? context.delete(model: Deal.self)
        try? context.delete(model: Contact.self)
        populate(context)
        try? context.save()
    }

    private static func daysAgo(_ d: Int, hour: Int = 11) -> Date {
        let cal = Calendar.current
        let base = cal.date(byAdding: .day, value: -d, to: .now) ?? .now
        return cal.date(bySettingHour: hour, minute: 0, second: 0, of: base) ?? base
    }

    private static func inDays(_ d: Int, hour: Int = 10) -> Date { daysAgo(-d, hour: hour) }

    @MainActor
    private static func populate(_ context: ModelContext) {
        struct C { let name, company, role, phone, email: String }
        let people: [C] = [
            C(name: "Айгерим Касымова", company: "ТОО «Алма Ритейл»", role: "Директор по закупкам", phone: "+7 701 555 12 34", email: "a.kasymova@almaretail.kz"),
            C(name: "Данияр Ахметов", company: "Steppe Logistics", role: "CEO", phone: "+7 777 210 45 67", email: "daniyar@steppelog.kz"),
            C(name: "Мадина Сейткали", company: "Клиника «Шипагер»", role: "Главный врач", phone: "+7 705 330 77 10", email: "madina@shipager.kz"),
            C(name: "Ерлан Нурланов", company: "Nomad Fitness", role: "Основатель", phone: "+7 747 812 00 55", email: "erlan@nomadfit.kz"),
            C(name: "Алия Жумабаева", company: "EduHub Астана", role: "Операционный директор", phone: "+7 702 404 88 21", email: "aliya@eduhub.kz"),
            C(name: "Тимур Байжанов", company: "ТОО «КазСтройМонтаж»", role: "Коммерческий директор", phone: "+7 701 909 14 14", email: "t.baizhanov@ksm.kz"),
            C(name: "Сауле Омарова", company: "Beauty Lab", role: "Владелец сети салонов", phone: "+7 778 123 45 00", email: "saule@beautylab.kz"),
            C(name: "Арман Тулегенов", company: "Qazaq Agro", role: "Финансовый директор", phone: "+7 705 777 31 31", email: "arman@qazaqagro.kz"),
            C(name: "Динара Абдрахманова", company: "Hotel Esil", role: "Генеральный менеджер", phone: "+7 707 600 20 20", email: "dinara@hotelesil.kz"),
            C(name: "Нурсултан Ермеков", company: "TechPark Almaty", role: "CTO", phone: "+7 776 345 67 89", email: "nursultan@techpark.kz"),
            C(name: "Жанна Ким", company: "Ким и партнёры", role: "Управляющий партнёр", phone: "+7 701 222 33 44", email: "zh.kim@kimlaw.kz"),
            C(name: "Бауыржан Садыков", company: "AutoCenter Shymkent", role: "Директор", phone: "+7 775 456 78 90", email: "baurzhan@autocenter.kz"),
        ]

        var contacts: [Contact] = []
        for (i, p) in people.enumerated() {
            let c = Contact(name: p.name, company: p.company, role: p.role, phone: p.phone, email: p.email, createdAt: daysAgo(90 - i * 5))
            context.insert(c)
            contacts.append(c)
        }

        struct D {
            let title: String; let amount: Double; let stage: DealStage; let contact: Int
            let created: Int; let lastTouch: Int; let source: String; let closeIn: Int?
        }
        let deals: [D] = [
            D(title: "Внедрение CRM для 40 менеджеров", amount: 12_500_000, stage: .negotiation, contact: 0, created: 34, lastTouch: 2, source: "Рекомендация", closeIn: 10),
            D(title: "GPS-мониторинг автопарка", amount: 8_200_000, stage: .proposal, contact: 1, created: 21, lastTouch: 9, source: "Сайт", closeIn: 20),
            D(title: "Онлайн-запись пациентов", amount: 3_400_000, stage: .qualified, contact: 2, created: 12, lastTouch: 3, source: "Instagram", closeIn: 30),
            D(title: "Абонементы и приложение для клуба", amount: 2_150_000, stage: .lead, contact: 3, created: 4, lastTouch: 4, source: "WhatsApp", closeIn: nil),
            D(title: "LMS для филиалов", amount: 6_700_000, stage: .proposal, contact: 4, created: 26, lastTouch: 12, source: "Выставка", closeIn: 15),
            D(title: "Учёт объектов и прорабов", amount: 18_000_000, stage: .negotiation, contact: 5, created: 48, lastTouch: 6, source: "Холодный звонок", closeIn: 7),
            D(title: "Сеть салонов: запись и лояльность", amount: 4_300_000, stage: .qualified, contact: 6, created: 9, lastTouch: 1, source: "Instagram", closeIn: 25),
            D(title: "Аналитика урожайности", amount: 9_800_000, stage: .lead, contact: 7, created: 3, lastTouch: 3, source: "Сайт", closeIn: nil),
            D(title: "Бронирование и CRM гостей", amount: 5_600_000, stage: .proposal, contact: 8, created: 17, lastTouch: 2, source: "Рекомендация", closeIn: 12),
            D(title: "Интеграция с 1С и Kaspi", amount: 2_900_000, stage: .lead, contact: 9, created: 2, lastTouch: 2, source: "Telegram", closeIn: nil),
            D(title: "Юридический документооборот", amount: 3_750_000, stage: .negotiation, contact: 10, created: 29, lastTouch: 15, source: "Рекомендация", closeIn: 5),
            D(title: "CRM для автосалона", amount: 4_800_000, stage: .qualified, contact: 11, created: 15, lastTouch: 8, source: "Сайт", closeIn: 21),
            // Закрытые сделки — для графика выручки
            D(title: "Пилот: 10 лицензий", amount: 1_900_000, stage: .won, contact: 0, created: 70, lastTouch: 50, source: "Рекомендация", closeIn: nil),
            D(title: "Мобильное приложение курьеров", amount: 5_200_000, stage: .won, contact: 1, created: 60, lastTouch: 38, source: "Сайт", closeIn: nil),
            D(title: "Чат-бот для записи", amount: 1_450_000, stage: .won, contact: 6, created: 45, lastTouch: 24, source: "Instagram", closeIn: nil),
            D(title: "Обучение персонала", amount: 950_000, stage: .won, contact: 4, created: 40, lastTouch: 17, source: "Выставка", closeIn: nil),
            D(title: "Склад и остатки", amount: 3_100_000, stage: .won, contact: 5, created: 35, lastTouch: 10, source: "Холодный звонок", closeIn: nil),
            D(title: "Портал для клиентов", amount: 2_600_000, stage: .won, contact: 8, created: 30, lastTouch: 4, source: "Рекомендация", closeIn: nil),
            D(title: "Сайт-визитка", amount: 700_000, stage: .lost, contact: 3, created: 50, lastTouch: 33, source: "WhatsApp", closeIn: nil),
            D(title: "Табель для смен", amount: 1_200_000, stage: .lost, contact: 11, created: 44, lastTouch: 26, source: "Сайт", closeIn: nil),
        ]

        var created: [Deal] = []
        for d in deals {
            let contact = contacts[d.contact]
            let deal = Deal(title: d.title, amount: d.amount, stage: d.stage, source: d.source, contact: contact, createdAt: daysAgo(d.created), expectedClose: d.closeIn.map { inDays($0) })
            deal.stageChangedAt = daysAgo(max(d.lastTouch, min(d.created, d.lastTouch + 6)))
            if !d.stage.isOpen { deal.closedAt = daysAgo(d.lastTouch) }
            context.insert(deal)
            created.append(deal)

            context.insert(Activity(kind: .note, title: "Сделка создана", body: "Источник: \(d.source)", date: daysAgo(d.created), contact: contact, deal: deal))
            context.insert(Activity(kind: lastTouchKind(for: d.stage), title: lastTouchTitle(for: d.stage), body: lastTouchBody(for: d.title, stage: d.stage), date: daysAgo(d.lastTouch, hour: 15), contact: contact, deal: deal))
        }

        // Подробная история для главной сделки — хорошо смотрится на демо.
        let hero = created[0]
        let aigerim = contacts[0]
        context.insert(Activity(kind: .meeting, title: "Демо для отдела продаж", body: "Показали воронку и ИИ-бриф. Понравились голосовые заметки. Просят интеграцию с WhatsApp и отчёт по KPI менеджеров.", date: daysAgo(20, hour: 14), contact: aigerim, deal: hero))
        context.insert(Activity(kind: .email, title: "Отправлено КП", body: "КП на 40 лицензий + внедрение, срок 6 недель.", date: daysAgo(14), contact: aigerim, deal: hero))
        context.insert(Activity(kind: .call, title: "Звонок с финдиректором", body: "Бюджет согласован на 12,5 млн ₸. Хотят скидку 5% при годовой оплате. Решение — до конца месяца.", date: daysAgo(2, hour: 16), contact: aigerim, deal: hero))

        // Задачи
        let tasks: [(String, Int?, Int, Int?, Bool)] = [
            ("Отправить договор с годовой скидкой 5%", 0, 0, 0, true),
            ("Созвониться по GPS-трекерам и ценам", -2, 1, 1, false),
            ("Подготовить демо онлайн-записи", 1, 2, 2, true),
            ("Узнать количество тренеров и залов", 0, 3, 3, false),
            ("Напомнить про КП по LMS", -4, 4, 4, true),
            ("Согласовать график внедрения с прорабами", 2, 5, 5, false),
            ("Отправить кейс сети салонов", 0, 6, 6, false),
            ("Назначить встречу с агрономами", 3, 7, 7, false),
            ("Пригласить на тест-драйв бронирования", 1, 8, 8, false),
            ("Запросить доступы к 1С", 5, 9, 9, false),
            ("Финальные правки договора с юристами", -1, 10, 10, false),
        ]
        for t in tasks {
            let item = TaskItem(title: t.0, due: t.1.map { inDays($0, hour: 12) }, isAIGenerated: t.4, contact: contacts[t.2], deal: t.3.map { created[$0] })
            item.createdAt = daysAgo(3)
            context.insert(item)
        }
        let done = TaskItem(title: "Провести демо для отдела продаж", due: daysAgo(20), contact: aigerim, deal: hero)
        done.isDone = true
        done.doneAt = daysAgo(20)
        context.insert(done)

        // Предварительные ИИ-оценки, чтобы карточки выглядели «умными» сразу.
        hero.aiScore = 78
        hero.aiMomentum = "rising"
        hero.aiRationale = "Бюджет согласован с финдиректором, есть чёткий срок решения. Клиент активно вовлечён: демо, КП и звонок за последние 3 недели."
        hero.aiRisksRaw = "Запрос скидки 5% может затянуть согласование\nНужна интеграция с WhatsApp — уточнить сроки"
        hero.aiNextAction = "Сегодня отправить договор с годовой скидкой 5% и предложить созвон в четверг для подписания."
        hero.aiScoredAt = daysAgo(1)

        let legal = created[10]
        legal.aiScore = 38
        legal.aiMomentum = "falling"
        legal.aiRationale = "15 дней без контакта на этапе переговоров — сделка остывает. Финальные правки договора просрочены."
        legal.aiRisksRaw = "Долгая пауза в коммуникации\nПросроченная задача по договору\nВозможен конкурент"
        legal.aiNextAction = "Позвонить Жанне сегодня и предложить закрыть правки на 30-минутной встрече."
        legal.aiScoredAt = daysAgo(1)

        try? context.save()
    }

    private static func lastTouchKind(for stage: DealStage) -> ActivityKind {
        switch stage {
        case .lead: .message
        case .qualified: .call
        case .proposal: .email
        case .negotiation: .meeting
        case .won: .stage
        case .lost: .stage
        }
    }

    private static func lastTouchTitle(for stage: DealStage) -> String {
        switch stage {
        case .lead: "Входящая заявка"
        case .qualified: "Квалификационный звонок"
        case .proposal: "Отправлено коммерческое предложение"
        case .negotiation: "Встреча по условиям"
        case .won: "Сделка закрыта успешно 🎉"
        case .lost: "Сделка проиграна"
        }
    }

    private static func lastTouchBody(for title: String, stage: DealStage) -> String {
        switch stage {
        case .lead: "Клиент оставил заявку: «\(title)». Нужно связаться и выяснить потребность."
        case .qualified: "Есть бюджет и ЛПР. Обсудили сроки и текущие процессы."
        case .proposal: "КП отправлено, ждём обратную связь."
        case .negotiation: "Обсуждаем цену, сроки внедрения и условия оплаты."
        case .won: "Оплата получена."
        case .lost: "Выбрали более дешёвое решение."
        }
    }
}
