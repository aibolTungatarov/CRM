import SwiftUI
import SwiftData

struct AssistantView: View {
    @Environment(\.modelContext) private var context
    @Environment(AIService.self) private var ai
    @Environment(AssistantAgent.self) private var agent
    @State private var input = ""
    @FocusState private var focused: Bool

    private let suggestions = [
        "Какие сделки под угрозой?",
        "Сколько денег в воронке и какой прогноз?",
        "Что мне сделать сегодня в первую очередь?",
        "Создай задачу позвонить Айгерим завтра",
        "Покажи все сделки на этапе переговоров",
        "Переведи сделку с Hotel Esil в переговоры",
    ]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if agent.items.isEmpty { welcome }
                        ForEach(agent.items) { item in
                            ChatBubble(item: item).id(item.id)
                        }
                        if agent.isWorking {
                            HStack(spacing: 8) {
                                ThinkingDots()
                                Text("Думаю…").font(.footnote).foregroundStyle(.secondary)
                            }
                            .padding(.leading, 4)
                            .id("typing")
                        }
                    }
                    .padding()
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: agent.items.count) { _, _ in
                    if let id = agent.items.last?.id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                }
                .onChange(of: agent.isWorking) { _, working in
                    if working { withAnimation { proxy.scrollTo("typing", anchor: .bottom) } }
                }
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Спроси CRM")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { AIBadge(text: ai.isLive ? "Claude" : "Демо").fixedSize() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { withAnimation { agent.reset() } } label: { Image(systemName: "square.and.pencil") }
                        .disabled(agent.items.isEmpty || agent.isWorking)
                }
            }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(Theme.aiGradient)
                Text("Ваш ИИ-ассистент по продажам")
                    .font(.title2.weight(.bold))
                Text("Спрашивайте о клиентах, сделках и задачах обычными словами. Ассистент сам найдёт данные в CRM, посчитает прогноз и может создавать задачи или двигать сделки.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 20)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(suggestions, id: \.self) { s in
                    Button { send(s) } label: {
                        HStack {
                            Text(s).font(.subheadline).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(Theme.purple)
                        }
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Спросите что-нибудь…", text: $input, axis: .vertical)
                .lineLimit(1...5)
                .focused($focused)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
                .onSubmit { send(input) }
            Button { send(input) } label: {
                Image(systemName: "arrow.up")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.aiGradient, in: Circle())
            }
            .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || agent.isWorking)
            .opacity(input.trimmingCharacters(in: .whitespaces).isEmpty || agent.isWorking ? 0.5 : 1)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func send(_ text: String) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !agent.isWorking else { return }
        input = ""
        Haptics.soft()
        Task { await agent.send(message, ai: ai, context: context) }
    }
}

struct ChatBubble: View {
    let item: ChatItem

    private var attributed: AttributedString {
        (try? AttributedString(markdown: item.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(item.text)
    }

    var body: some View {
        switch item.role {
        case .user:
            HStack {
                Spacer(minLength: 50)
                Text(item.text)
                    .font(.body)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Theme.aiGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .transition(.move(edge: .trailing).combined(with: .opacity))
        case .assistant:
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Theme.aiGradient, in: Circle())
                Text(attributed)
                    .font(.body)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Spacer(minLength: 30)
            }
            .transition(.move(edge: .leading).combined(with: .opacity))
        case .tool:
            Label(item.text, systemImage: "gearshape.2.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.purple)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.purple.opacity(0.1), in: Capsule())
                .padding(.leading, 34)
                .transition(.scale.combined(with: .opacity))
        case .error:
            Label(item.text, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
                .padding(.leading, 34)
        }
    }
}
