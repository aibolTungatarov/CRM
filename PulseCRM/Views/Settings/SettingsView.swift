import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Environment(AIService.self) private var ai

    @State private var testing = false
    @State private var testResult: (ok: Bool, text: String)?
    @State private var confirmReset = false
    @State private var showKey = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section("Профиль") {
                    TextField("Ваше имя", text: $settings.userName)
                }

                Section {
                    HStack {
                        Group {
                            if showKey {
                                TextField("sk-ant-…", text: $settings.apiKey)
                            } else {
                                SecureField("sk-ant-…", text: $settings.apiKey)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                        Button { showKey.toggle() } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Picker("Модель", selection: $settings.model) {
                        ForEach(AIModelOption.all) { option in
                            VStack(alignment: .leading) {
                                Text(option.name)
                                Text(option.note).font(.caption).foregroundStyle(.secondary)
                            }
                            .tag(option.id)
                        }
                    }
                    .pickerStyle(.navigationLink)

                    Toggle("Демо-режим без ИИ", isOn: $settings.forceDemo)

                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            Label("Проверить подключение", systemImage: "bolt.horizontal.circle")
                            Spacer()
                            if testing { ProgressView() }
                        }
                    }
                    .disabled(testing || !settings.hasLiveAI)

                    if let testResult {
                        Label(testResult.text, systemImage: testResult.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .font(.footnote)
                            .foregroundStyle(testResult.ok ? .green : .red)
                    }
                } header: {
                    HStack { Text("ИИ · Claude"); Spacer(); AIBadge(text: ai.statusLabel) }
                } footer: {
                    Text("Ключ хранится в Keychain устройства. Получить его можно в Claude Console (console.anthropic.com). Без ключа приложение работает в демо-режиме на локальных эвристиках.")
                }

                Section("Данные") {
                    Button("Восстановить демо-данные", role: .destructive) { confirmReset = true }
                }

                Section("О приложении") {
                    LabeledContent("Версия", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                    LabeledContent("Хранилище", value: "SwiftData, на устройстве")
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } }
            }
            .confirmationDialog("Удалить все данные и загрузить демо-набор заново?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Восстановить", role: .destructive) {
                    SeedData.reset(context)
                    ai.brief = nil
                    Haptics.success()
                }
            }
        }
    }

    private func testConnection() async {
        guard let client = ai.client else { return }
        testing = true
        testResult = nil
        defer { testing = false }
        do {
            let response = try await client.createMessage(
                system: "Ответь одним коротким предложением.",
                messages: [["role": "user", "content": "Скажи «Pulse CRM подключена» и ничего больше."]],
                effort: "low",
                maxTokens: 2000
            )
            let text = ClaudeClient.text(of: response)
            testResult = (true, text.isEmpty ? "Подключено" : text)
        } catch {
            testResult = (false, error.localizedDescription)
        }
    }
}
