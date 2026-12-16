import Foundation
import SwiftData
import SwiftUI

// MARK: - Enums

enum DealStage: String, CaseIterable, Identifiable, Codable {
    case lead, qualified, proposal, negotiation, won, lost

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lead: "Новый лид"
        case .qualified: "Квалификация"
        case .proposal: "КП отправлено"
        case .negotiation: "Переговоры"
        case .won: "Успешно"
        case .lost: "Проиграна"
        }
    }

    var shortTitle: String {
        switch self {
        case .lead: "Лид"
        case .qualified: "Квал."
        case .proposal: "КП"
        case .negotiation: "Перег."
        case .won: "Успех"
        case .lost: "Отказ"
        }
    }

    var icon: String {
        switch self {
        case .lead: "sparkle"
        case .qualified: "checklist"
        case .proposal: "doc.text"
        case .negotiation: "bubble.left.and.bubble.right"
        case .won: "trophy"
        case .lost: "xmark.octagon"
        }
    }

    var color: Color {
        switch self {
        case .lead: Color(red: 0.40, green: 0.62, blue: 1.00)
        case .qualified: Color(red: 0.36, green: 0.33, blue: 0.96)
        case .proposal: Color(red: 0.66, green: 0.33, blue: 0.97)
        case .negotiation: Color(red: 0.98, green: 0.58, blue: 0.20)
        case .won: Color(red: 0.20, green: 0.78, blue: 0.47)
        case .lost: Color(red: 0.94, green: 0.33, blue: 0.38)
        }
    }

    /// Базовая вероятность закрытия, пока ИИ не оценил сделку.
    var baseProbability: Int {
        switch self {
        case .lead: 10
        case .qualified: 25
        case .proposal: 45
        case .negotiation: 70
        case .won: 100
        case .lost: 0
        }
    }

    var isOpen: Bool { self != .won && self != .lost }

    static var openStages: [DealStage] { [.lead, .qualified, .proposal, .negotiation] }
}

enum ActivityKind: String, CaseIterable, Codable {
    case note, call, meeting, message, email, voice, stage, ai, scan

    var title: String {
        switch self {
        case .note: "Заметка"
        case .call: "Звонок"
        case .meeting: "Встреча"
        case .message: "Сообщение"
        case .email: "Письмо"
        case .voice: "Голосовая заметка"
        case .stage: "Смена этапа"
        case .ai: "ИИ"
        case .scan: "Визитка"
        }
    }

    var icon: String {
        switch self {
        case .note: "note.text"
        case .call: "phone.fill"
        case .meeting: "person.2.fill"
        case .message: "message.fill"
        case .email: "envelope.fill"
        case .voice: "waveform"
        case .stage: "arrow.right.circle.fill"
        case .ai: "sparkles"
        case .scan: "person.text.rectangle"
        }
    }

    var color: Color {
        switch self {
        case .note: .gray
        case .call: .green
        case .meeting: .blue
        case .message: .teal
        case .email: .indigo
        case .voice: .pink
        case .stage: .orange
        case .ai: .purple
        case .scan: .cyan
        }
    }
}

// MARK: - Models

@Model
final class Contact {
    var id: UUID = UUID()
    var name: String = ""
    var company: String = ""
    var role: String = ""
    var phone: String = ""
    var email: String = ""
    var notes: String = ""
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \Deal.contact)
    var deals: [Deal] = []

    @Relationship(deleteRule: .cascade, inverse: \Activity.contact)
    var activities: [Activity] = []

    @Relationship(deleteRule: .nullify, inverse: \TaskItem.contact)
    var tasks: [TaskItem] = []

    init(name: String, company: String = "", role: String = "", phone: String = "", email: String = "", notes: String = "", createdAt: Date = .now) {
        self.name = name
        self.company = company
        self.role = role
        self.phone = phone
        self.email = email
        self.notes = notes
        self.createdAt = createdAt
    }

    var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map { String($0) }
        return letters.joined().uppercased()
    }

    var openDeals: [Deal] { deals.filter { $0.stage.isOpen } }

    var lifetimeValue: Double { deals.filter { $0.stage == .won }.reduce(0) { $0 + $1.amount } }

    var lastInteraction: Date? { activities.map(\.date).max() }

    var subtitle: String {
        [role, company].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

@Model
final class Deal {
    var id: UUID = UUID()
    var title: String = ""
    var amount: Double = 0
    var stageRaw: String = DealStage.lead.rawValue
    var source: String = ""
    var createdAt: Date = Date()
    var stageChangedAt: Date = Date()
    var expectedClose: Date?
    var closedAt: Date?

    // ИИ-оценка
    var aiScore: Int?
    var aiRationale: String = ""
    var aiNextAction: String = ""
    var aiRisksRaw: String = ""
    var aiMomentum: String = ""
    var aiScoredAt: Date?

    var contact: Contact?

    @Relationship(deleteRule: .cascade, inverse: \Activity.deal)
    var activities: [Activity] = []

    @Relationship(deleteRule: .cascade, inverse: \TaskItem.deal)
    var tasks: [TaskItem] = []

    init(title: String, amount: Double, stage: DealStage = .lead, source: String = "", contact: Contact? = nil, createdAt: Date = .now, expectedClose: Date? = nil) {
        self.title = title
        self.amount = amount
        self.stageRaw = stage.rawValue
        self.source = source
        self.contact = contact
        self.createdAt = createdAt
        self.stageChangedAt = createdAt
        self.expectedClose = expectedClose
    }

    var stage: DealStage {
        get { DealStage(rawValue: stageRaw) ?? .lead }
        set { stageRaw = newValue.rawValue }
    }

    var probability: Int {
        if !stage.isOpen { return stage.baseProbability }
        return aiScore ?? stage.baseProbability
    }

    var weightedAmount: Double { amount * Double(probability) / 100 }

    var risks: [String] {
        aiRisksRaw.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    var lastActivityDate: Date { activities.map(\.date).max() ?? createdAt }

    var daysSinceActivity: Int {
        Calendar.current.dateComponents([.day], from: lastActivityDate, to: .now).day ?? 0
    }

    var daysInStage: Int {
        Calendar.current.dateComponents([.day], from: stageChangedAt, to: .now).day ?? 0
    }

    var isStale: Bool { stage.isOpen && daysSinceActivity >= 7 }

    var openTasks: [TaskItem] { tasks.filter { !$0.isDone } }

    /// Перемещает сделку на новый этап и пишет событие в историю.
    func move(to newStage: DealStage, in context: ModelContext) {
        guard newStage != stage else { return }
        let old = stage
        stage = newStage
        stageChangedAt = .now
        closedAt = newStage.isOpen ? nil : .now
        let activity = Activity(kind: .stage, title: "\(old.title) → \(newStage.title)", body: "", contact: contact, deal: self)
        context.insert(activity)
    }
}

@Model
final class Activity {
    var id: UUID = UUID()
    var kindRaw: String = ActivityKind.note.rawValue
    var title: String = ""
    var body: String = ""
    var date: Date = Date()
    var contact: Contact?
    var deal: Deal?

    init(kind: ActivityKind, title: String, body: String = "", date: Date = .now, contact: Contact? = nil, deal: Deal? = nil) {
        self.kindRaw = kind.rawValue
        self.title = title
        self.body = body
        self.date = date
        self.contact = contact
        self.deal = deal
    }

    var kind: ActivityKind { ActivityKind(rawValue: kindRaw) ?? .note }
}

@Model
final class TaskItem {
    var id: UUID = UUID()
    var title: String = ""
    var due: Date?
    var isDone: Bool = false
    var doneAt: Date?
    var isAIGenerated: Bool = false
    var createdAt: Date = Date()
    var contact: Contact?
    var deal: Deal?

    init(title: String, due: Date? = nil, isAIGenerated: Bool = false, contact: Contact? = nil, deal: Deal? = nil) {
        self.title = title
        self.due = due
        self.isAIGenerated = isAIGenerated
        self.contact = contact
        self.deal = deal
    }

    var isOverdue: Bool {
        guard let due, !isDone else { return false }
        return due < Calendar.current.startOfDay(for: .now)
    }

    var isDueToday: Bool {
        guard let due else { return false }
        return Calendar.current.isDateInToday(due)
    }

    func toggle() {
        isDone.toggle()
        doneAt = isDone ? .now : nil
    }
}

// MARK: - Hashable

// @Model уже даёт Hashable через PersistentModel, но компилятор не всегда успевает
// раскрыть макрос до проверки navigationDestination(for:), поэтому объявляем явно.
extension Contact: Hashable {}
extension Deal: Hashable {}
