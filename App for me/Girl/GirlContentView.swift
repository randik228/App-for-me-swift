import SwiftUI

struct GirlContentView: View {

    @EnvironmentObject var pairSession: PairSession
    @State private var selectedTab: GirlTab = .home

    enum GirlTab {
        case home, tasks, shop, mail, settings
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            GirlHomeScreen(selectedTab: $selectedTab)
                .tabItem {
                    Image(systemName: "house.fill")
                    Text("Домашняя")
                }
                .tag(GirlTab.home)

            GirlTasksScreen()
                .tabItem {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Задания")
                }
                .tag(GirlTab.tasks)

            GirlShopScreen()
                .tabItem {
                    Image(systemName: "bag.fill")
                    Text("Магазин")
                }
                .tag(GirlTab.shop)

            MailScreen()
                .tabItem {
                    Image(systemName: "envelope.fill")
                    Text("Почта")
                }
                .tag(GirlTab.mail)

            GirlSettingsScreen()
                .tabItem {
                    Image(systemName: "gearshape.fill")
                    Text("Настройки")
                }
                .tag(GirlTab.settings)
        }
        .accentColor(.pink)
    }
}
