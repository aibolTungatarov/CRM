import SwiftUI
import SwiftData

struct ContactsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Contact.name) private var contacts: [Contact]
    @State private var search = ""
    @State private var showAdd = false

    private var filtered: [Contact] {
        guard !search.isEmpty else { return contacts }
        return contacts.filter {
            $0.name.localizedCaseInsensitiveContains(search)
                || $0.company.localizedCaseInsensitiveContains(search)
                || $0.phone.contains(search)
                || $0.email.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filtered) { contact in
                    NavigationLink(value: contact) {
                        ContactRow(contact: contact)
                    }
                    .swipeActions {
                        Button(role: .destructive) { context.delete(contact) } label: { Label("Удалить", systemImage: "trash") }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if filtered.isEmpty {
                    EmptyStateView(icon: "person.crop.circle.badge.plus", title: search.isEmpty ? "Клиентов пока нет" : "Ничего не найдено", subtitle: "Добавьте клиента вручную, голосом или сканом визитки.")
                }
            }
            .navigationTitle("Клиенты")
            .searchable(text: $search, prompt: "Имя, компания, телефон")
            .toolbar {
                Button { showAdd = true } label: { Image(systemName: "plus.circle.fill").font(.title3) }
            }
            .sheet(isPresented: $showAdd) { ContactEditSheet() }
            .navigationDestination(for: Contact.self) { ContactDetailView(contact: $0) }
            .navigationDestination(for: Deal.self) { DealDetailView(deal: $0) }
        }
    }
}

struct ContactRow: View {
    let contact: Contact
    var body: some View {
        HStack(spacing: 12) {
            AvatarView(name: contact.name, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.name).font(.body.weight(.semibold))
                Text(contact.subtitle.isEmpty ? contact.phone : contact.subtitle)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            let open = contact.openDeals
            if !open.isEmpty {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Formatters.money(open.reduce(0) { $0 + $1.amount }, compact: true)).font(.caption.weight(.bold))
                    Text("\(open.count) \(Formatters.plural(open.count, "сделка", "сделки", "сделок"))").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct ContactDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Bindable var contact: Contact

    @State private var showComposer = false
    @State private var showEdit = false
    @State private var showNewDeal = false
    @State private var showNote = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                quickActions
                stats
                dealsSection
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "История")
                    TimelineList(activities: contact.activities)
                }
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle(contact.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Изменить") { showEdit = true }
        }
        .sheet(isPresented: $showComposer) { MessageComposerView(contact: contact, deal: contact.openDeals.first) }
        .sheet(isPresented: $showEdit) { ContactEditSheet(contact: contact) }
        .sheet(isPresented: $showNewDeal) { DealEditSheet(presetContact: contact) }
        .sheet(isPresented: $showNote) { AddNoteSheet(contact: contact) }
    }

    private var header: some View {
        VStack(spacing: 10) {
            AvatarView(name: contact.name, size: 84)
                .shadow(color: Theme.purple.opacity(0.3), radius: 12, y: 6)
            Text(contact.name).font(.title2.weight(.bold))
            if !contact.subtitle.isEmpty {
                Text(contact.subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            HStack(spacing: 14) {
                if !contact.phone.isEmpty { Label(contact.phone, systemImage: "phone") }
                if !contact.email.isEmpty { Label(contact.email, systemImage: "envelope").lineLimit(1) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var digits: String { contact.phone.filter { $0.isNumber } }

    private var quickActions: some View {
        HStack(spacing: 10) {
            ActionButton(icon: "phone.fill", title: "Звонок", color: .green) {
                guard let url = URL(string: "tel:+\(digits)") else { return }
                context.insert(Activity(kind: .call, title: "Исходящий звонок", contact: contact))
                openURL(url)
            }
            ActionButton(icon: "message.fill", title: "WhatsApp", color: Color(red: 0.15, green: 0.75, blue: 0.4)) {
                guard let url = URL(string: "https://wa.me/\(digits)") else { return }
                openURL(url)
            }
            ActionButton(icon: "sparkles", title: "ИИ-письмо", color: Theme.purple) { showComposer = true }
            ActionButton(icon: "note.text", title: "Заметка", color: .blue) { showNote = true }
        }
    }

    private var stats: some View {
        HStack(spacing: 12) {
            KPITile(title: "В работе", value: Formatters.money(contact.openDeals.reduce(0) { $0 + $1.amount }, compact: true), caption: "\(contact.openDeals.count) \(Formatters.plural(contact.openDeals.count, "сделка", "сделки", "сделок"))", icon: "briefcase.fill", color: Theme.accent)
            KPITile(title: "Принёс выручки", value: Formatters.money(contact.lifetimeValue, compact: true), caption: contact.lastInteraction.map { "контакт \(Formatters.relativeDay($0))" } ?? "нет контактов", icon: "banknote.fill", color: .green)
        }
    }

    private var dealsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "Сделки")
                Button { showNewDeal = true } label: { Image(systemName: "plus.circle.fill") }
            }
            if contact.deals.isEmpty {
                Text("Сделок пока нет").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).card()
            }
            ForEach(contact.deals.sorted { $0.createdAt > $1.createdAt }) { deal in
                NavigationLink(value: deal) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(deal.title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                            StagePill(stage: deal.stage)
                        }
                        Spacer()
                        Text(Formatters.money(deal.amount, compact: true)).font(.subheadline.weight(.bold))
                    }
                    .card(padding: 14)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ContactEditSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var contact: Contact?

    @State private var name = ""
    @State private var company = ""
    @State private var role = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var notes = ""
    @State private var loaded = false
    @State private var showScanner = false

    var body: some View {
        NavigationStack {
            Form {
                if contact == nil {
                    Section {
                        Button { showScanner = true } label: {
                            Label("Заполнить по визитке с ИИ", systemImage: "person.text.rectangle")
                        }
                    }
                }
                Section("Контакт") {
                    TextField("Имя и фамилия", text: $name)
                    TextField("Компания", text: $company)
                    TextField("Должность", text: $role)
                }
                Section("Связь") {
                    TextField("Телефон", text: $phone).keyboardType(.phonePad)
                    TextField("Email", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                }
                Section("Заметки") {
                    TextField("Заметки", text: $notes, axis: .vertical).lineLimit(3...8)
                }
            }
            .navigationTitle(contact == nil ? "Новый клиент" : "Клиент")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
            .sheet(isPresented: $showScanner) {
                CardScanSheet { person in
                    if !person.name.isEmpty { name = person.name }
                    if !person.company.isEmpty { company = person.company }
                    if !person.role.isEmpty { role = person.role }
                    if !person.phone.isEmpty { phone = person.phone }
                    if !person.email.isEmpty { email = person.email }
                }
            }
        }
    }

    private func load() {
        guard !loaded, let contact else { return }
        loaded = true
        name = contact.name; company = contact.company; role = contact.role
        phone = contact.phone; email = contact.email; notes = contact.notes
    }

    private func save() {
        if let contact {
            contact.name = name; contact.company = company; contact.role = role
            contact.phone = phone; contact.email = email; contact.notes = notes
        } else {
            let c = Contact(name: name, company: company, role: role, phone: phone, email: email, notes: notes)
            context.insert(c)
            context.insert(Activity(kind: .note, title: "Клиент добавлен", contact: c))
        }
        Haptics.success()
        dismiss()
    }
}
