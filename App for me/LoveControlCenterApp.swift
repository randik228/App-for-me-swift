import SwiftUI
import Supabase

@main
struct LoveControlCenterApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var eventsViewModel = EventsViewModel()
    @StateObject private var pairSession = PairSession()
    @StateObject private var themeManager = ThemeManager()
    @StateObject private var pairState = PairStateManager.shared

    @State private var isCheckingPair = true

    var body: some Scene {
        WindowGroup {
            rootView
                .preferredColorScheme(themeManager.current.colorScheme)
                .environmentObject(themeManager)
                .environmentObject(pairState)
        }
    }

    @ViewBuilder
    private var rootView: some View {
        if isCheckingPair {
            VStack(spacing: 16) {
                ProgressView()
                Text("Инициализация приложения...")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground))
            .onAppear {
                Task { await initializeApp() }
            }
        } else if pairSession.isPairComplete {
            if pairSession.selectedGender == "girl" {
                GirlContentView()
                    .environmentObject(pairSession)
                    .environmentObject(pairState)
                    .environmentObject(themeManager)
            } else {
                ContentView()
                    .onAppear { NotificationsManager.shared.requestAuthorization() }
                    .environmentObject(eventsViewModel)
                    .environmentObject(pairSession)
                    .environmentObject(pairState)
            }
        } else {
            if pairSession.selectedGender.isEmpty {
                PairGenderSelectionScreen()
                    .environmentObject(pairSession)
            } else {
                PairSetupScreen()
                    .environmentObject(pairSession)
            }
        }
    }
    
    private func initializeApp() async {
        // 1. Выполняем anonymous sign-in
        do {
            try await SupabaseClient.shared.client.auth.signInAnonymously()
            print("✅ Anonymous sign-in успешен")
        } catch {
            print("⚠️ Anonymous sign-in failed: \(error.localizedDescription)")
        }
        
        // 2. Проверяем, есть ли пара локально в UserDefaults
        let defaults = UserDefaults.standard
        if let savedPairId = defaults.string(forKey: "pair_id"),
           !savedPairId.isEmpty {
            print("🔗 Пара найдена локально: \(savedPairId)")

            let isConnected = defaults.bool(forKey: "pair_is_connected")
            let partnerConnected = defaults.bool(forKey: "pair_partner_connected")
            print("🔗 isConnected=\(isConnected), partnerConnected=\(partnerConnected)")

            if isConnected {
                // Пользователь прошёл регистрацию — входим в приложение
                // Функционал будет заблокирован через PairStateManager если партнёр не подключён
                print("✅ Пользователь зарегистрирован — доступ разрешён")
                await MainActor.run {
                    pairSession.pairId = savedPairId
                    pairSession.isConnected = true
                    pairSession.partnerConnected = partnerConnected
                    isCheckingPair = false
                }
                return
            } else {
                // isConnected = false — что-то не так, начинаем заново
                print("⚠️ isConnected=false, сбрасываем данные")
                await MainActor.run {
                    pairSession.clear()
                    isCheckingPair = false
                }
                return
            }
        }
        
        // 3. Если пары нет локально - нужно загрузить через PairSetupScreen
        await MainActor.run {
            isCheckingPair = false
        }
    }
}
