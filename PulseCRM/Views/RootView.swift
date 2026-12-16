import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case home, deals, capture, contacts, assistant
}

@MainActor
@Observable
final class AppRouter {
    var tab: AppTab = .home
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @State private var router = AppRouter()
    @State private var assistant = AssistantAgent()

    var body: some View {
        TabView(selection: $router.tab) {
            DashboardView()
                .tabItem { Label("Главная", systemImage: "square.grid.2x2.fill") }
                .tag(AppTab.home)

            PipelineView()
                .tabItem { Label("Сделки", systemImage: "rectangle.split.3x1.fill") }
                .tag(AppTab.deals)

            CaptureView()
                .tabItem { Label("Захват", systemImage: "waveform.circle.fill") }
                .tag(AppTab.capture)

            ContactsView()
                .tabItem { Label("Клиенты", systemImage: "person.2.fill") }
                .tag(AppTab.contacts)

            AssistantView()
                .tabItem { Label("Ассистент", systemImage: "sparkles") }
                .tag(AppTab.assistant)
        }
        .environment(router)
        .environment(assistant)
        .task { SeedData.seedIfNeeded(context) }
    }
}
