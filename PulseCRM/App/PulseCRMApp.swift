import SwiftUI
import SwiftData

@main
struct PulseCRMApp: App {
    @State private var settings: AppSettings
    @State private var ai: AIService

    private let container: ModelContainer = {
        let schema = Schema([Contact.self, Deal.self, Activity.self, TaskItem.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Не удалось открыть базу данных: \(error)")
        }
    }()

    init() {
        let settings = AppSettings()
        _settings = State(initialValue: settings)
        _ai = State(initialValue: AIService(settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(ai)
                .environment(\.locale, Locale(identifier: "ru_RU"))
                .tint(Theme.accent)
        }
        .modelContainer(container)
    }
}
