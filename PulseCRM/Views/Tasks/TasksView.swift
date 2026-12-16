import SwiftUI
import SwiftData

struct TaskRow: View {
    @Bindable var task: TaskItem
    var showContext = true

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                withAnimation(.spring(duration: 0.35)) { task.toggle() }
                if task.isDone { Haptics.success() }
            } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(task.isDone ? Color.green : (task.isOverdue ? Color.red : Color.secondary))
                    .symbolEffect(.bounce, value: task.isDone)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(task.title)
                        .font(.subheadline)
                        .strikethrough(task.isDone)
                        .foregroundStyle(task.isDone ? .secondary : .primary)
                    if task.isAIGenerated {
                        Image(systemName: "sparkles").font(.caption2).foregroundStyle(Theme.aiGradient)
                    }
                }
                HStack(spacing: 6) {
                    if let due = task.due {
                        Label(Formatters.relativeDay(due), systemImage: "calendar")
                            .foregroundStyle(task.isOverdue ? .red : .secondary)
                    }
                    if showContext, let name = task.contact?.name ?? task.deal?.contact?.name {
                        Text("·").foregroundStyle(.secondary)
                        Text(name).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .font(.caption)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct TasksView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \TaskItem.due) private var tasks: [TaskItem]
    @State private var showAdd = false
    @State private var showDone = false

    private var open: [TaskItem] { tasks.filter { !$0.isDone } }

    private struct TaskGroup { let title: String; let items: [TaskItem] }

    private var groups: [TaskGroup] {
        let cal = Calendar.current
        let overdue = open.filter(\.isOverdue)
        let today = open.filter { $0.isDueToday }
        let tomorrow = open.filter { $0.due.map { cal.isDateInTomorrow($0) } ?? false }
        let later = open.filter { t in
            guard let d = t.due else { return true }
            return !t.isOverdue && !cal.isDateInToday(d) && !cal.isDateInTomorrow(d)
        }
        return [TaskGroup(title: "Просрочено", items: overdue), TaskGroup(title: "Сегодня", items: today), TaskGroup(title: "Завтра", items: tomorrow), TaskGroup(title: "Позже", items: later)].filter { !$0.items.isEmpty }
    }

    var body: some View {
        List {
            if open.isEmpty {
                EmptyStateView(icon: "checkmark.seal.fill", title: "Все задачи выполнены", subtitle: "Новые задачи появятся из голосовых заметок или чата с ассистентом.")
                    .listRowBackground(Color.clear)
            }
            ForEach(groups, id: \.title) { group in
                Section {
                    ForEach(group.items) { task in
                        TaskRow(task: task)
                            .swipeActions {
                                Button(role: .destructive) { context.delete(task) } label: { Label("Удалить", systemImage: "trash") }
                            }
                    }
                } header: {
                    Text("\(group.title) · \(group.items.count)").foregroundStyle(group.title == "Просрочено" ? .red : .secondary)
                }
            }
            let done = tasks.filter(\.isDone)
            if !done.isEmpty {
                Section {
                    DisclosureGroup("Выполнено · \(done.count)", isExpanded: $showDone) {
                        ForEach(done) { TaskRow(task: $0) }
                    }
                }
            }
        }
        .navigationTitle("Задачи")
        .toolbar {
            Button { showAdd = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
        }
        .sheet(isPresented: $showAdd) { AddTaskSheet() }
    }
}

struct AddTaskSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var contact: Contact?
    var deal: Deal?

    @State private var title = ""
    @State private var hasDue = true
    @State private var due = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now

    var body: some View {
        NavigationStack {
            Form {
                TextField("Что нужно сделать?", text: $title, axis: .vertical)
                Toggle("Срок", isOn: $hasDue)
                if hasDue {
                    DatePicker("Дата", selection: $due, displayedComponents: [.date, .hourAndMinute])
                }
                if let name = contact?.name ?? deal?.contact?.name {
                    LabeledContent("Клиент", value: name)
                }
                if let deal { LabeledContent("Сделка", value: deal.title) }
            }
            .navigationTitle("Новая задача")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") {
                        let task = TaskItem(title: title, due: hasDue ? due : nil, contact: contact ?? deal?.contact, deal: deal)
                        context.insert(task)
                        Haptics.success()
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
