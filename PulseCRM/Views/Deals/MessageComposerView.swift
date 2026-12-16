import SwiftUI
import SwiftData

/// ИИ-генератор сообщений клиенту: цель → канал → тон → язык → готовый текст.
struct MessageComposerView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(AIService.self) private var ai
    @Environment(AppSettings.self) private var settings

    let contact: Contact?
    let deal: Deal?

    @State private var goal = ""
    @State private var channel: MessageChannel = .whatsapp
    @State private var tone: MessageTone = .friendly
    @State private var language: MessageLanguage = .ru
    @State private var subject = ""
    @State private var message = ""
    @State private var generating = false
    @State private var error: String?
    @State private var copied = false

    private var goalPresets: [String] {
        var presets = ["Напомнить о себе после паузы", "Отправить КП и предложить созвон", "Поблагодарить за встречу и зафиксировать договорённости", "Предложить скидку за быстрое решение", "Перенести встречу"]
        if let next = deal?.aiNextAction, !next.isEmpty { presets.insert(next, at: 0) }
        return presets
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    recipient
                    goalSection
                    optionsSection
                    generateButton
                    if generating {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack { ThinkingDots(); Text("Пишу сообщение…").font(.subheadline.weight(.medium)) }
                            ShimmerLines(lines: 4)
                        }
                        .card()
                    } else if !message.isEmpty {
                        resultSection
                    }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("ИИ-сообщение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
            }
            .onAppear { if goal.isEmpty { goal = goalPresets.first ?? "" } }
        }
    }

    private var recipient: some View {
        HStack(spacing: 12) {
            AvatarView(name: contact?.name ?? "?", size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(contact?.name ?? "Клиент").font(.headline)
                Text(deal?.title ?? contact?.company ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            AIBadge(text: ai.isLive ? "Claude" : "Демо")
        }
        .card()
    }

    private var goalSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Цель сообщения").font(.subheadline.weight(.semibold))
            TextField("Например: напомнить про КП", text: $goal, axis: .vertical)
                .lineLimit(1...4)
                .padding(12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(goalPresets, id: \.self) { preset in
                        Button { goal = preset } label: {
                            Text(preset)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(goal == preset ? Theme.purple.opacity(0.18) : Theme.card, in: Capsule())
                                .foregroundStyle(goal == preset ? Theme.purple : .primary)
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: 260)
                    }
                }
            }
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Канал", selection: $channel) {
                ForEach(MessageChannel.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Тон", selection: $tone) {
                ForEach(MessageTone.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Язык", selection: $language) {
                ForEach(MessageLanguage.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private var generateButton: some View {
        Button {
            Task { await generate() }
        } label: {
            HStack {
                Image(systemName: "sparkles")
                Text(message.isEmpty ? "Сгенерировать" : "Другой вариант")
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.aiGradient, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: Theme.purple.opacity(0.35), radius: 10, y: 5)
        }
        .disabled(generating || goal.trimmingCharacters(in: .whitespaces).isEmpty)
        .opacity(generating ? 0.6 : 1)
    }

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if channel == .email {
                TextField("Тема", text: $subject)
                    .font(.subheadline.weight(.semibold))
                    .padding(10)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
            }
            TextEditor(text: $message)
                .font(.body)
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = channel == .email && !subject.isEmpty ? "\(subject)\n\n\(message)" : message
                    copied = true
                    Haptics.tap()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Label(copied ? "Скопировано" : "Копировать", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button { send() } label: {
                    Label("Отправить", systemImage: channel.icon).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.purple)
            }
        }
        .card()
        .aiGlow()
    }

    private func generate() async {
        generating = true
        error = nil
        defer { generating = false }
        let context = deal.map { $0.aiContext().asPrompt }
            ?? contact.map { c in "Клиент: \(c.name), \(c.subtitle). История: " + c.activities.sorted { $0.date > $1.date }.prefix(8).map { "\($0.title) \($0.body)" }.joined(separator: "; ") }
            ?? ""
        let request = DraftRequest(
            contactName: contact?.name ?? "Клиент",
            company: contact?.company ?? "",
            dealContext: context,
            goal: goal,
            channel: channel,
            tone: tone,
            language: language,
            senderName: settings.userName
        )
        do {
            let result = try await ai.provider.draftMessage(request)
            withAnimation(.spring) {
                subject = result.subject
                message = result.message
            }
            Haptics.soft()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func encode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private func send() {
        let digits = (contact?.phone ?? "").filter(\.isNumber)
        let text = encode(message)
        var url: URL?
        switch channel {
        case .whatsapp: url = URL(string: "https://wa.me/\(digits)?text=\(text)")
        case .telegram: url = URL(string: "tg://msg?text=\(text)")
        case .email:
            let s = encode(subject)
            url = URL(string: "mailto:\(contact?.email ?? "")?subject=\(s)&body=\(text)")
        }
        let kind: ActivityKind = channel == .email ? .email : .message
        self.context.insert(Activity(kind: kind, title: "\(channel.title): сообщение отправлено", body: message, contact: contact ?? deal?.contact, deal: deal))
        if let url { openURL(url) }
        dismiss()
    }
}
