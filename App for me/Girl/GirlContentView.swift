import SwiftUI

struct GirlContentView: View {

    @EnvironmentObject var pairSession: PairSession
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var pairState: PairStateManager
    @State private var selectedTab: GirlTab = .home
    @State private var showProfileSheet = false

    enum GirlTab {
        case home, tasks, shop, mail, settings
    }

    @Environment(\.colorScheme) var colorScheme

    private var girlBg: Color {
        colorScheme == .dark
            ? Color(red: 0.12, green: 0.08, blue: 0.18)
            : Color(red: 1.0, green: 0.94, blue: 0.97)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            GirlHomeScreen(selectedTab: $selectedTab)
                .tabItem {
                    Image(systemName: "house.fill")
                    Text("Домашняя")
                }
                .tag(GirlTab.home)

            PairGatingView { GirlTasksScreen() }
                .tabItem {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Задания")
                }
                .tag(GirlTab.tasks)

            PairGatingView { GirlShopScreen() }
                .tabItem {
                    Image(systemName: "bag.fill")
                    Text("Магазин")
                }
                .tag(GirlTab.shop)

            PairGatingView { MailScreen() }
                .tabItem {
                    Image(systemName: "envelope.fill")
                    Text("Почта")
                }
                .tag(GirlTab.mail)

            GirlSettingsScreen()
                .environmentObject(themeManager)
                .environmentObject(pairState)
                .tabItem {
                    Image(systemName: "gearshape.fill")
                    Text("Настройки")
                }
                .tag(GirlTab.settings)
        }
        .tint(Color(red: 0.55, green: 0.35, blue: 1.0))
        .background(girlBg.ignoresSafeArea())
        .task {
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
