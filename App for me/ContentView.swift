import SwiftUI

struct ContentView: View {

    @EnvironmentObject var eventsViewModel: EventsViewModel
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var pairState: PairStateManager
    @EnvironmentObject var pairSession: PairSession
    @State private var showFillProfile = false
    @State private var showProfileSheet = false

    var body: some View {
        TabView {
            DashboardView()
                .tabItem {
                    Image(systemName: "heart.circle.fill")
                    Text("Сводка")
                }

            PairGatingView { ContentEditorScreen() }
                .tabItem {
                    Image(systemName: "square.and.pencil")
                    Text("Контент")
                }

            PairGatingView { MailScreen() }
                .tabItem {
                    Image(systemName: "envelope.fill")
                    Text("Почта")
                }

            PairGatingView { AchievementsScreen() }
                .tabItem {
                    Image(systemName: "rosette")
                    Text("Достижения")
                }

            SettingsScreen()
                .environmentObject(themeManager)
                .environmentObject(pairState)
                .tabItem {
                    Image(systemName: "gearshape.fill")
                    Text("Настройки")
                }
        }
        .task {
            if eventsViewModel.events.isEmpty {
                await eventsViewModel.loadEvents()
            }
            await pairState.load()
            if !pairState.isPairActive { pairState.startPolling() }
        }
        .sheet(isPresented: $pairState.showFillProfilePrompt) {
            FillProfilePromptView()
                .environmentObject(pairState)
                .environmentObject(pairSession)
        }
        .sheet(isPresented: $showProfileSheet) {
            ProfileScreen()
                .environmentObject(pairState)
                .environmentObject(pairSession)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openProfileScreen)) { _ in
            showProfileSheet = true
        }
    }
}
