import SwiftUI
import SwiftData

struct PipelineView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Deal.amount, order: .reverse) private var deals: [Deal]

    @State private var search = ""
    @State private var showClosed = false
    @State private var showAdd = false
    @State private var targetedStage: DealStage?
    @State private var celebrate = false

    private var stages: [DealStage] { showClosed ? DealStage.allCases : DealStage.openStages + [.won] }

    private func stageDeals(_ stage: DealStage) -> [Deal] {
        deals.filter { deal in
            guard deal.stage == stage else { return false }
            guard !search.isEmpty else { return true }
            return deal.title.localizedCaseInsensitiveContains(search)
                || (deal.contact?.name.localizedCaseInsensitiveContains(search) ?? false)
                || (deal.contact?.company.localizedCaseInsensitiveContains(search) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(stages) { stage in
                        column(stage)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .scrollTargetBehavior(.viewAligned)
            .background(Theme.background)
            .navigationTitle("Воронка")
            .searchable(text: $search, prompt: "Сделка, клиент, компания")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(showClosed ? "Скрыть отказы" : "Все этапы") {
                        withAnimation { showClosed.toggle() }
                    }
                    .font(.subheadline)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                }
            }
            .navigationDestination(for: Deal.self) { DealDetailView(deal: $0) }
            .navigationDestination(for: Contact.self) { ContactDetailView(contact: $0) }
            .sheet(isPresented: $showAdd) { DealEditSheet() }
            .overlay { if celebrate { ConfettiView().allowsHitTesting(false) } }
        }
    }

    private func column(_ stage: DealStage) -> some View {
        let items = stageDeals(stage)
        let total = items.reduce(0) { $0 + $1.amount }
        let isTarget = targetedStage == stage

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(stage.color).frame(width: 10, height: 10)
                Text(stage.title).font(.headline)
                Text("\(items.count)")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(stage.color.opacity(0.15), in: Capsule())
                    .foregroundStyle(stage.color)
                Spacer()
            }
            Text(Formatters.money(total, compact: true))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 10) {
                    ForEach(items) { deal in
                        NavigationLink(value: deal) {
                            DealCard(deal: deal)
                        }
                        .buttonStyle(.plain)
                        .draggable(deal.id.uuidString) {
                            DealCard(deal: deal).frame(width: 260).opacity(0.9)
                        }
                        .contextMenu {
                            ForEach(DealStage.allCases.filter { $0 != deal.stage }) { s in
                                Button { move(deal, to: s) } label: { Label(s.title, systemImage: s.icon) }
                            }
                        }
                    }
                    if items.isEmpty {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                            .foregroundStyle(.secondary.opacity(0.4))
                            .frame(height: 80)
                            .overlay(Text("Перетащите сюда").font(.caption).foregroundStyle(.secondary))
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .padding(12)
        .frame(width: 290)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(isTarget ? stage.color.opacity(0.12) : Color(.tertiarySystemGroupedBackground).opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(stage.color.opacity(isTarget ? 0.8 : 0), lineWidth: 2)
        )
        .scaleEffect(isTarget ? 1.02 : 1)
        .animation(.spring(duration: 0.25), value: isTarget)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first, let deal = deals.first(where: { $0.id.uuidString == id }) else { return false }
            move(deal, to: stage)
            return true
        } isTargeted: { targeted in
            if targeted { targetedStage = stage } else if targetedStage == stage { targetedStage = nil }
        }
    }

    private func move(_ deal: Deal, to stage: DealStage) {
        guard deal.stage != stage else { return }
        withAnimation(.spring(duration: 0.4)) {
            deal.move(to: stage, in: context)
        }
        try? context.save()
        if stage == .won {
            Haptics.success()
            celebrate = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { celebrate = false }
        } else {
            Haptics.tap()
        }
    }
}

struct DealCard: View {
    let deal: Deal

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(deal.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                if deal.stage.isOpen {
                    ScoreRing(score: deal.probability, size: 34, lineWidth: 3.5)
                        .overlay(alignment: .topTrailing) {
                            if deal.aiScore != nil {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(3)
                                    .background(Theme.aiGradient, in: Circle())
                                    .offset(x: 5, y: -5)
                            }
                        }
                }
            }

            Text(Formatters.money(deal.amount))
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)

            HStack(spacing: 8) {
                AvatarView(name: deal.contact?.name ?? "?", size: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(deal.contact?.name ?? "Без клиента").font(.caption.weight(.medium)).lineLimit(1)
                    Text(deal.contact?.company ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }

            HStack(spacing: 6) {
                if deal.isStale {
                    Tag(text: "\(deal.daysSinceActivity) дн. без контакта", color: .red, icon: "snowflake")
                } else {
                    Tag(text: Formatters.ago(deal.lastActivityDate), color: .secondary, icon: "clock")
                }
                if deal.openTasks.contains(where: \.isOverdue) {
                    Tag(text: "просрочено", color: .orange, icon: "exclamationmark.circle")
                }
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 3)
    }
}

struct Tag: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon) }
            Text(text).lineLimit(1)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }
}

/// Праздничное конфетти при выигранной сделке.
struct ConfettiView: View {
    private struct Piece {
        let x: CGFloat
        let delay: Double
        let speed: CGFloat
        let spin: Double
        let color: Color
        let size: CGFloat
    }

    @State private var start = Date()
    private let pieces: [Piece] = (0..<90).map { _ in
        Piece(
            x: .random(in: 0...1),
            delay: .random(in: 0...0.5),
            speed: .random(in: 300...650),
            spin: .random(in: -6...6),
            color: [Theme.accent, Theme.purple, Theme.pink, .orange, .green, .yellow].randomElement()!,
            size: .random(in: 6...12)
        )
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSince(start)
                for p in pieces {
                    let lt = t - p.delay
                    guard lt > 0 else { continue }
                    let y = -20 + CGFloat(lt) * p.speed
                    guard y < size.height + 20 else { continue }
                    let x = p.x * size.width + sin(CGFloat(lt) * 3 + p.x * 10) * 30
                    var c = ctx
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(lt * p.spin))
                    c.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 4, width: p.size, height: p.size / 2)), with: .color(p.color))
                }
            }
        }
        .ignoresSafeArea()
        .onAppear { start = Date() }
    }
}
