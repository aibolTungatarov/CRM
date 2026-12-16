import SwiftUI
import SwiftData

struct DealDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(AIService.self) private var ai
    @Bindable var deal: Deal

    @State private var scoring = false
    @State private var scoreError: String?
    @State private var showComposer = false
    @State private var showTask = false
    @State private var showNote = false
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var celebrate = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerCard
                stagePicker
                aiCard
                actions
                tasksSection
                timeline
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle(deal.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button { showEdit = true } label: { Label("Редактировать", systemImage: "pencil") }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Удалить сделку", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .sheet(isPresented: $showComposer) {
            MessageComposerView(contact: deal.contact, deal: deal)
        }
        .sheet(isPresented: $showTask) { AddTaskSheet(contact: deal.contact, deal: deal) }
        .sheet(isPresented: $showNote) { AddNoteSheet(contact: deal.contact, deal: deal) }
        .sheet(isPresented: $showEdit) { DealEditSheet(deal: deal) }
        .confirmationDialog("Удалить сделку «\(deal.title)»?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                context.delete(deal)
                dismiss()
            }
        }
        .overlay { if celebrate { ConfettiView().allowsHitTesting(false) } }
        .task {
            if deal.aiScore == nil && deal.stage.isOpen { await score() }
        }
    }

    // MARK: Header

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                StagePill(stage: deal.stage)
                Spacer()
                if !deal.source.isEmpty {
                    Tag(text: deal.source, color: .secondary, icon: "arrow.down.left.circle")
                }
            }
            Text(Formatters.money(deal.amount))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
            Text(deal.title).font(.headline)

            if let contact = deal.contact {
                NavigationLink(value: contact) {
                    HStack(spacing: 10) {
                        AvatarView(name: contact.name, size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(contact.name).font(.subheadline.weight(.semibold))
                            Text(contact.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 16) {
                InfoChip(icon: "calendar", title: "Закрытие", value: deal.expectedClose.map(Formatters.shortDate) ?? "—")
                InfoChip(icon: "hourglass", title: "На этапе", value: "\(deal.daysInStage) дн.")
                InfoChip(icon: "clock", title: "Контакт", value: Formatters.relativeDay(deal.lastActivityDate))
            }
        }
        .card()
    }

    private var stagePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DealStage.allCases) { stage in
                    Button {
                        guard stage != deal.stage else { return }
                        withAnimation(.spring) { deal.move(to: stage, in: context) }
                        if stage == .won {
                            Haptics.success()
                            celebrate = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { celebrate = false }
                        } else { Haptics.tap() }
                    } label: {
                        Label(stage.title, systemImage: stage.icon)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .foregroundStyle(stage == deal.stage ? .white : stage.color)
                            .background(stage == deal.stage ? AnyShapeStyle(stage.color) : AnyShapeStyle(stage.color.opacity(0.12)), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: AI

    private var aiCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                AIBadge(text: "Анализ сделки")
                Spacer()
                Button {
                    Task { await score() }
                } label: {
                    Label(deal.aiScore == nil ? "Оценить" : "Обновить", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                }
                .disabled(scoring)
            }

            if scoring {
                HStack(spacing: 14) {
                    ScoreRing(score: nil, size: 72, lineWidth: 7)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ИИ изучает историю сделки…").font(.subheadline.weight(.semibold))
                        ShimmerLines(lines: 2)
                    }
                }
            } else if let score = deal.aiScore {
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 6) {
                        ScoreRing(score: score, size: 72, lineWidth: 7)
                        momentumLabel
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Вероятность закрытия").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(deal.aiRationale).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !deal.risks.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(deal.risks, id: \.self) { risk in
                            Label(risk, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                    }
                }

                if !deal.aiNextAction.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Следующий лучший шаг", systemImage: "bolt.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.purple)
                        Text(deal.aiNextAction).font(.subheadline.weight(.medium))
                        HStack {
                            Button {
                                let task = TaskItem(title: deal.aiNextAction, due: Calendar.current.date(byAdding: .day, value: 1, to: .now), isAIGenerated: true, contact: deal.contact, deal: deal)
                                context.insert(task)
                                Haptics.success()
                            } label: {
                                Label("В задачи", systemImage: "plus.circle.fill").font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .tint(Theme.purple)
                            Button { showComposer = true } label: {
                                Label("Написать клиенту", systemImage: "paperplane.fill").font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.purple)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }
                if let date = deal.aiScoredAt {
                    Text("Оценено \(Formatters.ago(date)) · \(ai.statusLabel)").font(.caption2).foregroundStyle(.tertiary)
                }
            } else if let scoreError {
                Text(scoreError).font(.footnote).foregroundStyle(.red)
            } else {
                Text("Нажмите «Оценить», чтобы ИИ посчитал вероятность закрытия и подсказал следующий шаг.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
        .aiGlow()
    }

    private var momentumLabel: some View {
        let (icon, text, color): (String, String, Color) = {
            switch deal.aiMomentum {
            case "rising": return ("arrow.up.right", "Растёт", .green)
            case "falling": return ("arrow.down.right", "Остывает", .red)
            default: return ("arrow.right", "Стабильно", .orange)
            }
        }()
        return Label(text, systemImage: icon)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
    }

    private func score() async {
        scoring = true
        scoreError = nil
        defer { scoring = false }
        do {
            let result = try await ai.provider.scoreDeal(deal.aiContext())
            withAnimation(.spring) {
                deal.aiScore = max(0, min(100, result.winProbability))
                deal.aiMomentum = result.momentum
                deal.aiRationale = result.rationale
                deal.aiRisksRaw = result.risks.joined(separator: "\n")
                deal.aiNextAction = result.nextBestAction
                deal.aiScoredAt = .now
            }
        } catch {
            scoreError = error.localizedDescription
        }
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: 10) {
            ActionButton(icon: "sparkles", title: "Написать", color: Theme.purple) { showComposer = true }
            ActionButton(icon: "phone.fill", title: "Звонок", color: .green) {
                if let phone = deal.contact?.phone, let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                    context.insert(Activity(kind: .call, title: "Исходящий звонок", contact: deal.contact, deal: deal))
                    openURL(url)
                }
            }
            ActionButton(icon: "checklist", title: "Задача", color: .orange) { showTask = true }
            ActionButton(icon: "note.text", title: "Заметка", color: .blue) { showNote = true }
        }
    }

    private var tasksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Задачи", trailing: deal.openTasks.isEmpty ? nil : "\(deal.openTasks.count) открыто")
            if deal.tasks.isEmpty {
                Text("Задач пока нет").font(.subheadline).foregroundStyle(.secondary).card()
            } else {
                VStack(spacing: 0) {
                    ForEach(deal.tasks.sorted { ($0.isDone ? 1 : 0, $0.due ?? .distantFuture) < ($1.isDone ? 1 : 0, $1.due ?? .distantFuture) }) { task in
                        TaskRow(task: task, showContext: false)
                    }
                }
                .card(padding: 12)
            }
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "История")
            TimelineList(activities: deal.activities)
        }
    }
}

struct InfoChip: View {
    let icon: String
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: icon).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ActionButton: View {
    let icon: String
    let title: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 44, height: 44)
                    .background(color.opacity(0.13), in: Circle())
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

struct TimelineList: View {
    let activities: [Activity]

    var body: some View {
        let sorted = activities.sorted { $0.date > $1.date }
        VStack(alignment: .leading, spacing: 0) {
            if sorted.isEmpty {
                Text("История пуста").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(sorted.enumerated()), id: \.element.id) { index, activity in
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Image(systemName: activity.kind.icon)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(activity.kind.color.gradient, in: Circle())
                        if index < sorted.count - 1 {
                            Rectangle().fill(Color.secondary.opacity(0.2)).frame(width: 2).frame(maxHeight: .infinity)
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(activity.title).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(Formatters.shortDate(activity.date)).font(.caption2).foregroundStyle(.secondary)
                        }
                        if !activity.body.isEmpty {
                            Text(activity.body).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
        }
        .card()
    }
}

struct AddNoteSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var contact: Contact?
    var deal: Deal?

    @State private var kind: ActivityKind = .note
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Тип", selection: $kind) {
                    ForEach([ActivityKind.note, .call, .meeting, .message, .email], id: \.self) { k in
                        Label(k.title, systemImage: k.icon).tag(k)
                    }
                }
                TextField("Что произошло?", text: $text, axis: .vertical)
                    .lineLimit(4...10)
            }
            .navigationTitle("Новая запись")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        let title = text.split(separator: "\n").first.map { String($0.prefix(60)) } ?? kind.title
                        context.insert(Activity(kind: kind, title: kind == .note ? title : kind.title, body: kind == .note ? "" : text, contact: contact ?? deal?.contact, deal: deal))
                        Haptics.success()
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct DealEditSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Contact.name) private var contacts: [Contact]

    var deal: Deal?
    var presetContact: Contact?

    @State private var title = ""
    @State private var amountText = ""
    @State private var stage: DealStage = .lead
    @State private var source = ""
    @State private var contact: Contact?
    @State private var hasClose = false
    @State private var close = Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Сделка") {
                    TextField("Название", text: $title)
                    TextField("Сумма, ₸", text: $amountText)
                        .keyboardType(.numberPad)
                    Picker("Этап", selection: $stage) {
                        ForEach(DealStage.allCases) { Text($0.title).tag($0) }
                    }
                    TextField("Источник (сайт, Instagram…)", text: $source)
                }
                Section("Клиент") {
                    Picker("Клиент", selection: $contact) {
                        Text("Не выбран").tag(Contact?.none)
                        ForEach(contacts) { c in Text(c.name).tag(Contact?.some(c)) }
                    }
                }
                Section {
                    Toggle("Ожидаемая дата закрытия", isOn: $hasClose)
                    if hasClose { DatePicker("Дата", selection: $close, displayedComponents: .date) }
                }
            }
            .navigationTitle(deal == nil ? "Новая сделка" : "Сделка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить", action: save)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let deal {
            title = deal.title
            amountText = deal.amount > 0 ? String(Int(deal.amount)) : ""
            stage = deal.stage
            source = deal.source
            contact = deal.contact
            if let c = deal.expectedClose { hasClose = true; close = c }
        } else {
            contact = presetContact
        }
    }

    private func save() {
        let amount = Double(amountText.filter(\.isNumber)) ?? 0
        if let deal {
            deal.title = title
            deal.amount = amount
            deal.source = source
            deal.contact = contact
            deal.expectedClose = hasClose ? close : nil
            deal.move(to: stage, in: context)
        } else {
            let new = Deal(title: title, amount: amount, stage: stage, source: source, contact: contact, expectedClose: hasClose ? close : nil)
            context.insert(new)
            context.insert(Activity(kind: .note, title: "Сделка создана", body: source.isEmpty ? "" : "Источник: \(source)", contact: contact, deal: new))
        }
        Haptics.success()
        dismiss()
    }
}
