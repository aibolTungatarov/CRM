import SwiftUI
import SwiftData

/// Главная «вау»-фича: голос/текст/визитка → ИИ → готовые клиент, сделка и задачи.
struct CaptureView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case voice = "Голос", text = "Текст", card = "Визитка"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .voice: "mic.fill"
            case .text: "text.cursor"
            case .card: "person.text.rectangle"
            }
        }
    }

    enum Phase: Equatable {
        case input, analyzing, review, saved
    }

    @Environment(\.modelContext) private var context
    @Environment(AIService.self) private var ai
    @Query(sort: \Contact.name) private var contacts: [Contact]

    @State private var mode: Mode = .voice
    @State private var phase: Phase = .input
    @State private var speech = SpeechRecognizer()
    @State private var text = ""
    @State private var source: CaptureSource = .voice
    @State private var result: CaptureResult?
    @State private var error: String?
    @State private var showCardScanner = false
    @State private var savedDeal: Deal?
    @State private var savedContact: Contact?
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 22) {
                    switch phase {
                    case .input: inputView
                    case .analyzing: AnalyzingView(isLive: ai.isLive)
                    case .review:
                        if let binding = Binding($result) {
                            CaptureReviewView(result: binding, source: source, rawText: text, contacts: contacts, onCancel: resetAll, onSave: save)
                        }
                    case .saved: savedView
                    }
                }
                .padding()
                .animation(.spring(duration: 0.45), value: phase)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("ИИ-захват")
            .navigationDestination(for: Deal.self) { DealDetailView(deal: $0) }
            .navigationDestination(for: Contact.self) { ContactDetailView(contact: $0) }
            .sheet(isPresented: $showCardScanner) {
                CardScanSheet { person in
                    source = .businessCard
                    text = [person.name, person.company, person.role, person.phone, person.email].filter { !$0.isEmpty }.joined(separator: "\n")
                    result = CaptureResult(
                        contact: person, hasDeal: false,
                        deal: .init(title: "", amount: 0, stage: DealStage.lead.rawValue),
                        summary: "Контакт добавлен со скана визитки",
                        tasks: [.init(title: "Написать \(person.name.split(separator: " ").first.map(String.init) ?? "клиенту") и договориться о встрече", dueInDays: 1)],
                        sentiment: "neutral", keyFacts: []
                    )
                    phase = .review
                }
            }
        }
    }

    // MARK: Input

    private var inputView: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text("Расскажите о встрече —\nИИ сделает остальное")
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("Клиент, сделка, сумма и задачи появятся в CRM автоматически")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 8)

            Picker("Режим", selection: $mode) {
                ForEach(Mode.allCases) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: mode) { _, _ in if speech.isRecording { speech.stop() } }

            switch mode {
            case .voice: voiceInput
            case .text: textInput
            case .card: cardInput
            }

            if let error {
                Text(error).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
            }
        }
    }

    private var voiceInput: some View {
        VStack(spacing: 22) {
            MicOrb(isRecording: speech.isRecording, level: CGFloat(speech.level)) {
                Task {
                    if speech.isRecording {
                        speech.stop()
                        Haptics.tap()
                        if !speech.transcript.trimmingCharacters(in: .whitespaces).isEmpty {
                            text = speech.transcript
                            await analyze(source: .voice)
                        }
                    } else {
                        Haptics.tap()
                        await speech.start()
                    }
                }
            }
            .padding(.vertical, 10)

            Text(speech.isRecording ? "Говорите… нажмите, чтобы закончить" : "Нажмите и расскажите, как прошла встреча")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            if !speech.transcript.isEmpty || speech.isRecording {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Расшифровка", systemImage: "waveform").font(.caption.weight(.bold)).foregroundStyle(Theme.purple)
                    Text(speech.transcript.isEmpty ? "Слушаю…" : speech.transcript)
                        .font(.body)
                        .foregroundStyle(speech.transcript.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(.default, value: speech.transcript)
                }
                .card()
            }

            if let message = speech.errorMessage {
                VStack(spacing: 8) {
                    Text(message).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
                    Button("Ввести текстом") { mode = .text }.font(.footnote.weight(.semibold))
                }
            }
        }
    }

    private struct Sample: Hashable { let title: String; let text: String }

    private static let samples: [Sample] = [
        Sample(title: "Новый клиент", text: "Встретился с Ерболом Сапаровым из ТОО «Мега Строй», он коммерческий директор. Хотят CRM для 25 менеджеров, бюджет примерно 7 млн тенге. Решение примут до конца месяца, параллельно смотрят Битрикс. Нужно завтра отправить КП и назначить демо на следующей неделе. Телефон +7 701 234 56 78."),
        Sample(title: "Существующая сделка", text: "Созвонились с Айгерим Касымовой. Финдиректор согласовал бюджет, просят скидку 5% при годовой оплате. Сегодня отправить финальную версию договора, в пятницу созвониться для подписания."),
        Sample(title: "Лид из Instagram", text: "Новый лид из Instagram: Асель Муратова, сеть кофеен Coffee Day, 6 точек в Алматы. Интересует программа лояльности и онлайн-заказы, бюджет около 3 млн. Позвонить завтра утром и узнать сроки запуска."),
    ]

    private var textInput: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextEditor(text: $text)
                .frame(minHeight: 170)
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Например: «Встретился с Данияром из Steppe Logistics, бюджет 8 млн, завтра отправить КП…»")
                            .font(.body)
                            .foregroundStyle(.tertiary)
                            .padding(16)
                            .allowsHitTesting(false)
                    }
                }

            Text("Примеры для демо").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.samples, id: \.self) { sample in
                        Button { withAnimation { text = sample.text } } label: {
                            Label(sample.title, systemImage: "text.quote")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(Theme.card, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                Task { await analyze(source: .text) }
            } label: {
                Label("Разобрать с ИИ", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.aiGradient, in: RoundedRectangle(cornerRadius: 16))
                    .shadow(color: Theme.purple.opacity(0.35), radius: 10, y: 5)
            }
            .disabled(text.trimmingCharacters(in: .whitespaces).count < 10)
            .opacity(text.trimmingCharacters(in: .whitespaces).count < 10 ? 0.5 : 1)
        }
    }

    private var cardInput: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.text.rectangle.fill")
                .font(.system(size: 80))
                .foregroundStyle(Theme.aiGradient)
                .padding(.top, 20)
            Text("Сканируйте визитку на выставке или встрече — ИИ исправит ошибки распознавания и создаст карточку клиента.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { showCardScanner = true } label: {
                Label("Сканировать визитку", systemImage: "camera.viewfinder")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.aiGradient, in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    // MARK: Actions

    private func analyze(source: CaptureSource) async {
        self.source = source
        error = nil
        withAnimation { phase = .analyzing }
        do {
            let parsed = try await ai.provider.parseCapture(text, source: source, knownContacts: contacts.map { c in c.company.isEmpty ? c.name : "\(c.name) (\(c.company))" })
            result = parsed
            Haptics.success()
            withAnimation { phase = .review }
        } catch {
            self.error = error.localizedDescription
            withAnimation { phase = .input }
        }
    }

    private func save(_ plan: CaptureSavePlan) {
        guard let result else { return }

        // Контакт: существующий или новый.
        let contact: Contact
        if let existing = plan.existingContact {
            contact = existing
            if contact.company.isEmpty { contact.company = result.contact.company }
            if contact.role.isEmpty { contact.role = result.contact.role }
            if contact.phone.isEmpty { contact.phone = result.contact.phone }
            if contact.email.isEmpty { contact.email = result.contact.email }
        } else {
            contact = Contact(
                name: result.contact.name.isEmpty ? "Новый клиент" : result.contact.name,
                company: result.contact.company,
                role: result.contact.role,
                phone: result.contact.phone,
                email: result.contact.email
            )
            context.insert(contact)
        }

        // Сделка: новая, существующая или никакой.
        var deal: Deal?
        if plan.includeDeal {
            let stage = DealStage(rawValue: result.deal.stage) ?? .lead
            if let existing = plan.existingDeal {
                deal = existing
                if result.deal.amount > 0 { existing.amount = result.deal.amount }
                existing.move(to: stage, in: context)
            } else {
                let new = Deal(title: result.deal.title.isEmpty ? "Новая сделка" : result.deal.title, amount: result.deal.amount, stage: stage, source: source == .voice ? "Голосовая заметка" : (source == .businessCard ? "Визитка" : "Заметка"), contact: contact)
                context.insert(new)
                deal = new
            }
            // Старая ИИ-оценка устарела — сбросим, чтобы пересчитать.
            deal?.aiScore = nil
        }

        // Событие в истории.
        let kind: ActivityKind = source == .voice ? .voice : (source == .businessCard ? .scan : .note)
        var body = result.summary
        if !result.keyFacts.isEmpty { body += "\n" + result.keyFacts.map { "• \($0)" }.joined(separator: "\n") }
        context.insert(Activity(kind: kind, title: kind.title, body: body, contact: contact, deal: deal))

        // Задачи.
        for task in plan.tasks {
            let due = Calendar.current.date(byAdding: .day, value: task.dueInDays, to: Calendar.current.startOfDay(for: .now))?.addingTimeInterval(12 * 3600)
            context.insert(TaskItem(title: task.title, due: due, isAIGenerated: true, contact: contact, deal: deal))
        }

        try? context.save()
        savedContact = contact
        savedDeal = deal
        Haptics.success()
        withAnimation(.spring) { phase = .saved }
    }

    private func resetAll() {
        withAnimation {
            phase = .input
            result = nil
            text = ""
            speech.transcript = ""
            error = nil
        }
    }

    // MARK: Saved

    private var savedView: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 88))
                .foregroundStyle(Theme.aiGradient)
                .symbolEffect(.bounce, value: phase)
                .padding(.top, 40)
            Text("Готово!").font(.largeTitle.weight(.bold))
            Text("ИИ добавил данные в CRM. Ничего не нужно заполнять вручную.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)

            VStack(spacing: 10) {
                if let savedDeal {
                    Button { path.append(savedDeal) } label: {
                        Label("Открыть сделку", systemImage: "briefcase.fill")
                            .font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Theme.aiGradient, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                if let savedContact {
                    Button { path.append(savedContact) } label: {
                        Label("Открыть клиента", systemImage: "person.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                Button("Новая заметка", action: resetAll)
                    .font(.headline)
                    .padding(.top, 6)
            }
            .padding(.top, 10)
        }
    }
}

// MARK: - Микрофон

struct MicOrb: View {
    let isRecording: Bool
    let level: CGFloat
    let action: () -> Void

    @State private var breathe = false

    var body: some View {
        Button(action: action) {
            ZStack {
                ForEach(0..<3) { i in
                    Circle()
                        .stroke(Theme.aiGradient, lineWidth: 2)
                        .frame(width: 170, height: 170)
                        .scaleEffect(isRecording ? 1.05 + level * 0.5 + CGFloat(i) * 0.16 : 1)
                        .opacity(isRecording ? 0.55 - Double(i) * 0.15 : 0)
                }
                Circle()
                    .fill(Theme.aiAngular)
                    .frame(width: 170, height: 170)
                    .blur(radius: 26)
                    .opacity(0.55)
                    .scaleEffect(breathe ? 1.08 : 0.95)
                Circle()
                    .fill(Theme.aiGradient)
                    .frame(width: 150, height: 150)
                    .shadow(color: Theme.purple.opacity(0.5), radius: 20, y: 10)
                    .scaleEffect(isRecording ? 1 + level * 0.08 : (breathe ? 1.03 : 1))
                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
            }
            .animation(.easeOut(duration: 0.12), value: level)
            .animation(.spring(duration: 0.4), value: isRecording)
        }
        .buttonStyle(.plain)
        .frame(height: 240)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.8).repeatForever()) { breathe = true }
        }
    }
}

// MARK: - Анализ

struct AnalyzingView: View {
    let isLive: Bool
    @State private var step = 0
    @State private var spin = false
    private let steps = ["Понимаю контекст встречи", "Нахожу клиента и компанию", "Оцениваю сделку и сумму", "Формирую следующие шаги"]

    var body: some View {
        VStack(spacing: 28) {
            ZStack {
                Circle()
                    .stroke(Theme.aiAngular, lineWidth: 6)
                    .frame(width: 130, height: 130)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .blur(radius: 1)
                Circle().fill(Theme.purple.opacity(0.12)).frame(width: 110, height: 110)
                Image(systemName: "sparkles")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Theme.aiGradient)
                    .symbolEffect(.pulse)
            }
            .padding(.top, 50)
            .onAppear {
                withAnimation(.linear(duration: 2).repeatForever(autoreverses: false)) { spin = true }
            }

            Text(isLive ? "Claude анализирует заметку" : "Анализирую заметку (демо)")
                .font(.title3.weight(.bold))

            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, title in
                    HStack(spacing: 10) {
                        Group {
                            if index < step {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            } else if index == step {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "circle").foregroundStyle(.tertiary)
                            }
                        }
                        .frame(width: 22)
                        Text(title).font(.subheadline).foregroundStyle(index <= step ? .primary : .secondary)
                    }
                }
            }
            .card()
        }
        .task {
            for i in 1..<steps.count {
                try? await Task.sleep(nanoseconds: 700_000_000)
                withAnimation { step = i }
            }
        }
    }
}
