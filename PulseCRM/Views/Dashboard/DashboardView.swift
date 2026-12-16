import SwiftUI
import SwiftData
import Charts

struct DashboardView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AIService.self) private var ai
    @Environment(AppRouter.self) private var router
    @Query private var deals: [Deal]
    @Query(sort: \TaskItem.due) private var tasks: [TaskItem]

    @State private var showSettings = false
    @State private var briefLoading = false
    @State private var briefError: String?

    private var openDeals: [Deal] { deals.filter { $0.stage.isOpen } }
    private var pipelineTotal: Double { openDeals.reduce(0) { $0 + $1.amount } }
    private var forecast: Double { openDeals.reduce(0) { $0 + $1.weightedAmount } }
    private var wonLast30: Double {
        let since = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
        return deals.filter { $0.stage == .won && ($0.closedAt ?? .distantPast) >= since }.reduce(0) { $0 + $1.amount }
    }
    private var winRate: Int {
        let closed = deals.filter { !$0.stage.isOpen }
        guard !closed.isEmpty else { return 0 }
        return Int(Double(closed.filter { $0.stage == .won }.count) / Double(closed.count) * 100)
    }
    private var todayTasks: [TaskItem] { tasks.filter { !$0.isDone && ($0.isDueToday || $0.isOverdue) } }
    private var attentionDeals: [Deal] {
        openDeals
            .filter { $0.isStale || ($0.aiScore ?? 100) < 45 || $0.openTasks.contains(where: \.isOverdue) }
            .sorted { $0.amount > $1.amount }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    briefCard
                    kpiGrid
                    pipelineChart
                    revenueChart
                    if !attentionDeals.isEmpty { attentionSection }
                    tasksSection
                }
                .padding(.horizontal)
                .padding(.bottom, 30)
            }
            .background(Theme.background)
            .navigationDestination(for: Deal.self) { DealDetailView(deal: $0) }
            .navigationDestination(for: Contact.self) { ContactDetailView(contact: $0) }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .task { await loadBriefIfNeeded() }
            .refreshable { await loadBrief(force: true) }
        }
    }

    // MARK: Header

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        let base: String
        switch hour {
        case 5..<12: base = "Доброе утро"
        case 12..<18: base = "Добрый день"
        default: base = "Добрый вечер"
        }
        return settings.userName.isEmpty ? base : "\(base), \(settings.userName)"
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ru_RU"))).capitalized)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(greeting)
                    .font(.largeTitle.weight(.bold))
            }
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .background(Theme.card, in: Circle())
            }
        }
        .padding(.top, 8)
    }

    // MARK: AI Brief

    private var briefCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                AIBadge(text: "Бриф дня")
                Spacer()
                Text(ai.statusLabel).font(.caption).foregroundStyle(.white.opacity(0.8))
                Button {
                    Task { await loadBrief(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(briefLoading ? 360 : 0))
                        .animation(briefLoading ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: briefLoading)
                }
                .disabled(briefLoading)
            }

            if let brief = ai.brief, !briefLoading {
                Text(brief.headline)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(brief.insights, id: \.self) { insight in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: icon(for: insight.kind))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(insight.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                Text(insight.detail).font(.footnote).foregroundStyle(.white.opacity(0.85))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            } else if let briefError, !briefLoading {
                Text(briefError).font(.footnote).foregroundStyle(.white)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Анализирую воронку и задачи…").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    ShimmerLines(lines: 3).environment(\.colorScheme, .dark)
                }
            }
        }
        .padding(18)
        .background(
            ZStack {
                Theme.aiGradient
                Circle().fill(.white.opacity(0.12)).frame(width: 220).offset(x: 140, y: -90).blur(radius: 10)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Theme.purple.opacity(0.35), radius: 18, y: 10)
    }

    private func icon(for kind: String) -> String {
        switch kind {
        case "risk": "exclamationmark.triangle.fill"
        case "opportunity": "bolt.fill"
        default: "checkmark.circle.fill"
        }
    }

    private func snapshot() -> CRMSnapshot {
        CRMSnapshot(
            userName: settings.userName,
            today: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ru_RU"))),
            openDeals: openDeals.sorted { $0.amount > $1.amount }.prefix(12).map {
                "\($0.title) · \($0.contact?.name ?? "—") · \(Formatters.money($0.amount)) · \($0.stage.title) · вероятность \($0.probability)% · без контакта \($0.daysSinceActivity) дн."
            },
            staleDeals: openDeals.filter(\.isStale).map { "\($0.title) (\($0.contact?.name ?? "—"), \($0.daysSinceActivity) дн.)" },
            tasksToday: tasks.filter { !$0.isDone && $0.isDueToday }.map { "\($0.title)\($0.contact.map { " — \($0.name)" } ?? "")" },
            overdueTasks: tasks.filter(\.isOverdue).map { "\($0.title)\($0.contact.map { " — \($0.name)" } ?? "")" },
            pipelineTotal: pipelineTotal,
            weightedForecast: forecast,
            wonThisMonth: wonLast30
        )
    }

    private func loadBriefIfNeeded() async {
        if let date = ai.briefDate, Calendar.current.isDateInToday(date), ai.brief != nil { return }
        // Ждём, пока подгрузятся демо-данные при первом запуске.
        if deals.isEmpty { try? await Task.sleep(nanoseconds: 400_000_000) }
        await loadBrief(force: false)
    }

    private func loadBrief(force: Bool) async {
        guard !briefLoading else { return }
        briefLoading = true
        briefError = nil
        defer { briefLoading = false }
        do {
            let brief = try await ai.provider.dailyBrief(snapshot())
            withAnimation(.spring) {
                ai.brief = brief
                ai.briefDate = .now
            }
        } catch {
            briefError = error.localizedDescription
        }
    }

    // MARK: KPI

    private var kpiGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            KPITile(title: "В воронке", value: Formatters.money(pipelineTotal, compact: true), caption: "\(openDeals.count) открытых сделок", icon: "chart.bar.fill", color: Theme.accent)
            KPITile(title: "Прогноз", value: Formatters.money(forecast, compact: true), caption: "с учётом вероятности", icon: "sparkles", color: Theme.purple)
            KPITile(title: "Выиграно (30 дн.)", value: Formatters.money(wonLast30, compact: true), caption: "конверсия \(winRate)%", icon: "trophy.fill", color: .green)
            NavigationLink { TasksView() } label: {
                KPITile(title: "Задачи сегодня", value: "\(todayTasks.count)", caption: "\(tasks.filter(\.isOverdue).count) просрочено", icon: "checklist", color: .orange)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Charts

    private struct StageSum: Identifiable {
        let stage: DealStage
        let total: Double
        let count: Int
        var id: String { stage.rawValue }
    }

    private var stageSums: [StageSum] {
        DealStage.openStages.map { s in
            let ds = openDeals.filter { $0.stage == s }
            return StageSum(stage: s, total: ds.reduce(0) { $0 + $1.amount }, count: ds.count)
        }
    }

    private var pipelineChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Воронка", trailing: Formatters.money(pipelineTotal, compact: true))
            Chart(stageSums) { item in
                BarMark(
                    x: .value("Этап", item.stage.shortTitle),
                    y: .value("Сумма, млн ₸", item.total / 1_000_000)
                )
                .foregroundStyle(item.stage.color.gradient)
                .cornerRadius(8)
                .annotation(position: .top) {
                    Text("\(item.count)").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
            }
            .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine(); AxisValueLabel() } }
            .frame(height: 180)
        }
        .card()
        .onTapGesture { router.tab = .deals }
    }

    private struct WeekRevenue: Identifiable {
        let weekStart: Date
        let total: Double
        var id: Date { weekStart }
    }

    private var weeklyRevenue: [WeekRevenue] {
        let cal = Calendar.current
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        return (0..<8).reversed().map { offset in
            let start = cal.date(byAdding: .weekOfYear, value: -offset, to: thisWeek) ?? thisWeek
            let end = cal.date(byAdding: .weekOfYear, value: 1, to: start) ?? start
            let total = deals
                .filter { $0.stage == .won }
                .filter { guard let d = $0.closedAt else { return false }; return d >= start && d < end }
                .reduce(0) { $0 + $1.amount }
            return WeekRevenue(weekStart: start, total: total)
        }
    }

    private var revenueChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Выручка по неделям", trailing: "8 недель")
            Chart(weeklyRevenue) { item in
                AreaMark(
                    x: .value("Неделя", item.weekStart, unit: .weekOfYear),
                    y: .value("млн ₸", item.total / 1_000_000)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(LinearGradient(colors: [Theme.purple.opacity(0.35), Theme.purple.opacity(0.02)], startPoint: .top, endPoint: .bottom))

                LineMark(
                    x: .value("Неделя", item.weekStart, unit: .weekOfYear),
                    y: .value("млн ₸", item.total / 1_000_000)
                )
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                .foregroundStyle(Theme.aiGradient)

                PointMark(
                    x: .value("Неделя", item.weekStart, unit: .weekOfYear),
                    y: .value("млн ₸", item.total / 1_000_000)
                )
                .foregroundStyle(Theme.purple)
                .symbolSize(30)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
            .frame(height: 170)
        }
        .card()
    }

    // MARK: Attention

    private var attentionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Требуют внимания")
                AIBadge()
            }
            ForEach(attentionDeals.prefix(4)) { deal in
                NavigationLink(value: deal) {
                    HStack(spacing: 12) {
                        ScoreRing(score: deal.probability, size: 44, lineWidth: 4)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(deal.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(reason(for: deal)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Text(Formatters.money(deal.amount, compact: true)).font(.subheadline.weight(.semibold))
                    }
                    .card(padding: 12)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func reason(for deal: Deal) -> String {
        if deal.openTasks.contains(where: \.isOverdue) { return "Просрочена задача · \(deal.contact?.name ?? "")" }
        if deal.isStale { return "Нет контакта \(deal.daysSinceActivity) \(Formatters.plural(deal.daysSinceActivity, "день", "дня", "дней")) · \(deal.contact?.name ?? "")" }
        return deal.aiNextAction.isEmpty ? "Низкая вероятность закрытия" : deal.aiNextAction
    }

    // MARK: Tasks

    private var tasksSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Задачи на сегодня")
                NavigationLink("Все") { TasksView() }.font(.subheadline.weight(.semibold))
            }
            if todayTasks.isEmpty {
                Text("На сегодня всё сделано 🎉").font(.subheadline).foregroundStyle(.secondary).card()
            } else {
                VStack(spacing: 0) {
                    ForEach(todayTasks.prefix(6)) { task in
                        TaskRow(task: task)
                        if task.id != todayTasks.prefix(6).last?.id { Divider().padding(.leading, 40) }
                    }
                }
                .card(padding: 12)
            }
        }
    }
}

struct KPITile: View {
    let title: String
    let value: String
    let caption: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(color)
                    .frame(width: 30, height: 30)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))
                Spacer()
            }
            Text(value)
                .font(.title2.weight(.bold))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .contentTransition(.numericText())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold))
                Text(caption).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }
}
