import SwiftUI

struct CaptureSavePlan {
    var existingContact: Contact?
    var includeDeal: Bool
    var existingDeal: Deal?
    var tasks: [CaptureResult.TaskDraft]
}

/// Экран проверки: ИИ предложил карточку — менеджер правит и сохраняет одним нажатием.
struct CaptureReviewView: View {
    @Binding var result: CaptureResult
    let source: CaptureSource
    let rawText: String
    let contacts: [Contact]
    let onCancel: () -> Void
    let onSave: (CaptureSavePlan) -> Void

    @State private var linkExisting = true
    @State private var includeDeal = true
    @State private var existingDealID: UUID?
    @State private var selectedTasks: Set<Int> = []
    @State private var initialized = false
    @State private var showRaw = false

    private var match: Contact? {
        let tokens = result.contact.name.lowercased().split(separator: " ").map { String($0.prefix(4)) }
        guard !tokens.isEmpty else { return nil }
        return contacts.first { c in
            let name = c.name.lowercased()
            return tokens.allSatisfy { name.contains($0) }
        }
    }

    private var matchedOpenDeals: [Deal] {
        guard linkExisting, let match else { return [] }
        return match.openDeals
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            summaryCard
            contactCard
            if source != .businessCard || result.hasDeal { dealCard }
            tasksCard
            if !rawText.isEmpty { rawCard }

            Button {
                let plan = CaptureSavePlan(
                    existingContact: linkExisting ? match : nil,
                    includeDeal: includeDeal && (source != .businessCard || result.hasDeal),
                    existingDeal: matchedOpenDeals.first { $0.id == existingDealID },
                    tasks: selectedTasks.sorted().compactMap { result.tasks.indices.contains($0) ? result.tasks[$0] : nil }
                )
                onSave(plan)
            } label: {
                Label("Сохранить в CRM", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.aiGradient, in: RoundedRectangle(cornerRadius: 16))
                    .shadow(color: Theme.purple.opacity(0.35), radius: 10, y: 5)
            }
            Button("Отменить", role: .cancel, action: onCancel)
                .frame(maxWidth: .infinity)
        }
        .onAppear(perform: setup)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func setup() {
        guard !initialized else { return }
        initialized = true
        selectedTasks = Set(result.tasks.indices)
        includeDeal = result.hasDeal
        // Если клиент найден и у него одна открытая сделка — по умолчанию обновим её.
        if let match, match.openDeals.count == 1 { existingDealID = match.openDeals.first?.id }
    }

    // MARK: Summary

    private var sentimentEmoji: String {
        switch result.sentiment {
        case "positive": "😊"
        case "negative": "😟"
        default: "😐"
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AIBadge(text: "ИИ подготовил карточку")
                Spacer()
                Text(sentimentEmoji).font(.title2)
            }
            Text(result.summary).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            if !result.keyFacts.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(result.keyFacts, id: \.self) { fact in
                        Label(fact, systemImage: "lightbulb.fill")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .card()
        .aiGlow()
    }

    // MARK: Contact

    private var contactCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Клиент", systemImage: "person.fill").font(.headline)
            if let match {
                Toggle(isOn: $linkExisting.animation()) {
                    HStack(spacing: 8) {
                        AvatarView(name: match.name, size: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Найден в базе").font(.caption).foregroundStyle(.secondary)
                            Text(match.name).font(.subheadline.weight(.semibold))
                        }
                    }
                }
                .tint(Theme.purple)
            }
            if !(linkExisting && match != nil) {
                ReviewField(icon: "person", placeholder: "Имя", text: $result.contact.name)
                ReviewField(icon: "building.2", placeholder: "Компания", text: $result.contact.company)
                ReviewField(icon: "briefcase", placeholder: "Должность", text: $result.contact.role)
                ReviewField(icon: "phone", placeholder: "Телефон", text: $result.contact.phone)
                ReviewField(icon: "envelope", placeholder: "Email", text: $result.contact.email)
            }
        }
        .card()
    }

    // MARK: Deal

    private var dealCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $includeDeal.animation()) {
                Label("Сделка", systemImage: "briefcase.fill").font(.headline)
            }
            .tint(Theme.purple)

            if includeDeal {
                if !matchedOpenDeals.isEmpty {
                    Picker("Куда записать", selection: $existingDealID) {
                        Text("Новая сделка").tag(UUID?.none)
                        ForEach(matchedOpenDeals) { d in Text(d.title).tag(UUID?.some(d.id)) }
                    }
                    .pickerStyle(.menu)
                }
                if existingDealID == nil {
                    ReviewField(icon: "text.alignleft", placeholder: "Название сделки", text: $result.deal.title)
                }
                HStack {
                    Image(systemName: "tengesign").foregroundStyle(.secondary).frame(width: 22)
                    TextField("Сумма", value: $result.deal.amount, format: .number)
                        .keyboardType(.numberPad)
                        .font(.title3.weight(.bold))
                    Text("₸").foregroundStyle(.secondary)
                }
                .padding(10)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(DealStage.allCases) { stage in
                            let selected = result.deal.stage == stage.rawValue
                            Button { result.deal.stage = stage.rawValue } label: {
                                Text(stage.title)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .foregroundStyle(selected ? .white : stage.color)
                                    .background(selected ? AnyShapeStyle(stage.color) : AnyShapeStyle(stage.color.opacity(0.12)), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .card()
    }

    // MARK: Tasks

    private var tasksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Задачи", systemImage: "checklist").font(.headline)
                Spacer()
                Text("\(selectedTasks.count) из \(result.tasks.count)").font(.caption).foregroundStyle(.secondary)
            }
            if result.tasks.isEmpty {
                Text("ИИ не нашёл задач в заметке").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(result.tasks.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 10) {
                    Button {
                        if selectedTasks.contains(index) { selectedTasks.remove(index) } else { selectedTasks.insert(index) }
                        Haptics.soft()
                    } label: {
                        Image(systemName: selectedTasks.contains(index) ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(selectedTasks.contains(index) ? Theme.purple : .secondary)
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Задача", text: $result.tasks[index].title, axis: .vertical)
                            .font(.subheadline)
                        Stepper(value: $result.tasks[index].dueInDays, in: 0...60) {
                            Label(dueLabel(result.tasks[index].dueInDays), systemImage: "calendar")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .controlSize(.mini)
                    }
                }
                .opacity(selectedTasks.contains(index) ? 1 : 0.5)
            }
        }
        .card()
    }

    private func dueLabel(_ days: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
        return Formatters.relativeDay(date)
    }

    private var rawCard: some View {
        DisclosureGroup(isExpanded: $showRaw) {
            Text(rawText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        } label: {
            Label(source == .voice ? "Исходная расшифровка" : "Исходный текст", systemImage: "text.quote")
                .font(.subheadline.weight(.medium))
        }
        .card()
    }
}

struct ReviewField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 22)
            TextField(placeholder, text: $text)
        }
        .padding(10)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
    }
}
