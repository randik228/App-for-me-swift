import SwiftUI

struct ContentView: View {

    @EnvironmentObject var eventsViewModel: EventsViewModel
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        TabView {
            DashboardView()
                .tabItem {
                    Image(systemName: "heart.circle.fill")
                    Text("Сводка")
                }

            ContentEditorScreen()
                .tabItem {
                    Image(systemName: "square.and.pencil")
                    Text("Контент")
                }

            MailScreen()
                .tabItem {
                    Image(systemName: "envelope.fill")
                    Text("Почта")
                }

            AchievementsScreen()
                .tabItem {
                    Image(systemName: "rosette")
                    Text("Достижения")
                }

            CommandsScreen()
                .tabItem {
                    Image(systemName: "bolt.heart.fill")
                    Text("Команды")
                }

            SettingsScreen()
                .environmentObject(themeManager)
                .tabItem {
                    Image(systemName: "gearshape.fill")
                    Text("Настройки")
                }
        }
        .task {
            if eventsViewModel.events.isEmpty {
                await eventsViewModel.loadEvents()
            }
        }
    }
}
