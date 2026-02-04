import SwiftUI

struct ContentView: View {

    @EnvironmentObject var eventsViewModel: EventsViewModel

    var body: some View {
        TabView {
            DashboardView()
                .tabItem {
                    Image(systemName: "heart.circle.fill")
                    Text("Сводка")
                }

            EventsScreen()
                .tabItem {
                    Image(systemName: "list.bullet.rectangle")
                    Text("События")
                }

            ContentEditorScreen()
                .tabItem {
                    Image(systemName: "square.and.pencil")
                    Text("Контент")
                }
            
            CommandsScreen()
                .tabItem {
                    Image(systemName: "bolt.heart.fill")
                    Text("Команды")
                }
            
            SettingsScreen()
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
