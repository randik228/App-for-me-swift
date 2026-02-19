import SwiftUI
import Supabase

@main
struct LoveControlCenterApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var eventsViewModel = EventsViewModel()
    @StateObject private var pairSession = PairSession()
    
    @State private var isCheckingPair = true

    var body: some Scene {
        WindowGroup {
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
                    Task {
                        await initializeApp()
                    }
                }
            } else if pairSession.isPairComplete {
                // ТОЛЬКО ПОЛНАЯ ПАРА может видеть основное приложение
                // Выбираем интерфейс по полу
                if pairSession.selectedGender == "girl" {
                    GirlContentView()
                        .environmentObject(pairSession)
                } else {
                    ContentView()
                        .onAppear {
                            NotificationsManager.shared.requestAuthorization()
                        }
                        .environmentObject(eventsViewModel)
                        .environmentObject(pairSession)
                }
            } else {
                // Не полная пара - показываем экран регистрации
                if pairSession.selectedGender.isEmpty {
                    PairGenderSelectionScreen()
                        .environmentObject(pairSession)
                } else {
                    PairSetupScreen()
                        .environmentObject(pairSession)
                }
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
            
            // ВАЖНО: Проверяем что пара ПОЛНАЯ (оба партнера подключены)
            let isConnected = defaults.bool(forKey: "pair_is_connected")
            let partnerConnected = defaults.bool(forKey: "pair_partner_connected")
            let isPairComplete = isConnected && partnerConnected
            
            print("🔗 Проверка полноты пары: isConnected=\(isConnected), partnerConnected=\(partnerConnected), isPairComplete=\(isPairComplete)")
            
            if isPairComplete {
                // Пара полная - можно войти в приложение
                print("✅ Пара полная - доступ разрешен")
                await MainActor.run {
                    pairSession.pairId = savedPairId
                    pairSession.isConnected = isConnected
                    pairSession.partnerConnected = partnerConnected
                    isCheckingPair = false
                }
                return
            } else {
                // Пара неполная - очищаем все данные и начинаем заново
                print("⚠️ Пара неполная! Очищаем все данные и начинаем регистрацию заново")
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
