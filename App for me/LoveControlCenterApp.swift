import SwiftUI
import Supabase

@main
struct LoveControlCenterApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var eventsViewModel = EventsViewModel()
    @StateObject private var pairSession = PairSession()
    @StateObject private var themeManager = ThemeManager()
    @StateObject private var pairState = PairStateManager.shared
    @ObservedObject private var authManager = AuthManager.shared

    @State private var isCheckingPair = true
    @State private var appReady = false

    var body: some Scene {
        WindowGroup {
            rootView
                .preferredColorScheme(themeManager.current.colorScheme)
                .environmentObject(themeManager)
                .environmentObject(pairState)
                .onOpenURL { url in
                    print("🔗 onOpenURL: \(url)")
                    if url.scheme == "lovecontrol" {
                        authManager.handleRecoveryURL(url)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(
                    for: AuthManager.showResetPasswordNotification)
                ) { _ in
                    print("🔐 LoveControlCenterApp: получено уведомление showResetPassword")
                    showResetPasswordScreenViaUIKit()
                }
                .onChange(of: authManager.showResetPasswordScreen) { _, newValue in
                    // Оставляем onChange как резервный канал, но основной — Notification
                    guard newValue else { return }
                    print("🔐 LoveControlCenterApp: onChange showResetPasswordScreen=true (резерв)")
                }
                .alert("Ошибка восстановления", isPresented: $authManager.showRecoveryURLError) {
                    Button("OK") { authManager.showRecoveryURLError = false }
                } message: {
                    Text(authManager.recoveryURLError.isEmpty
                         ? "Ссылка недействительна или устарела. Запроси новое письмо."
                         : authManager.recoveryURLError)
                }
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
    
    /// Показывает ResetPasswordScreen через UIKit напрямую,
    /// сначала закрывая все sheets, потом презентуя как UIHostingController
    private func showResetPasswordScreenViaUIKit() {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
        else {
            print("❌ showResetPasswordScreenViaUIKit: не найден rootViewController")
            return
        }

        let resetVC = UIHostingController(rootView:
            ResetPasswordScreen(onDone: {
                if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                   let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController {
                    var top = root
                    while let p = top.presentedViewController { top = p }
                    top.dismiss(animated: true) {
                        AuthManager.shared.showResetPasswordScreen = false
                    }
                }
            })
        )
        resetVC.modalPresentationStyle = .fullScreen
        resetVC.isModalInPresentation = true

        // Закрываем ВСЕ открытые VCs через root.dismiss (закрывает всю стопку сразу),
        // затем с задержкой показываем reset screen
        func doPresent() {
            var top = root
            while let p = top.presentedViewController { top = p }

            if top == root {
                root.present(resetVC, animated: true) {
                    print("✅ ResetPasswordScreen показан через UIKit")
                }
            } else {
                // root.dismiss закрывает ВСЮ стопку presented VCs сразу
                root.dismiss(animated: true) {
                    // Дополнительная задержка после dismiss чтобы SwiftUI успел обработать
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        root.present(resetVC, animated: true) {
                            print("✅ ResetPasswordScreen показан через UIKit (после dismiss)")
                        }
                    }
                }
            }
        }

        // Проверяем не идёт ли сейчас анимация
        let isAnimating = root.isBeingPresented
            || root.isBeingDismissed
            || root.presentedViewController?.isBeingPresented == true
            || root.presentedViewController?.isBeingDismissed == true

        if isAnimating {
            print("🔐 Идёт анимация, ждём 0.8 сек...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { doPresent() }
        } else {
            // Небольшая задержка всегда — даём SwiftUI завершить любые pending обновления
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { doPresent() }
        }
    }

    /// Программно закрывает все presented UIViewController (sheets, modals)
    @MainActor
    private func dismissAllPresentedViewControllers() async {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            return
        }
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        if top != root {
            print("🔐 dismissAllPresentedViewControllers: закрываем \(type(of: top))")
            await withCheckedContinuation { continuation in
                top.dismiss(animated: true) {
                    continuation.resume()
                }
            }
        }
    }

    private func initializeApp() async {
        // 1. Проверяем текущую сессию ПЕРЕД любыми действиями
        let currentSession = try? await SupabaseClient.shared.client.auth.session

        // Если сессия есть и пользователь НЕ анонимный — это либо recovery, либо реальный логин
        // В обоих случаях НЕ трогаем сессию — не вызываем signInAnonymously
        let hasRealSession = currentSession != nil && !(currentSession?.user.isAnonymous ?? true)

        if hasRealSession {
            print("ℹ️ initializeApp: есть реальная сессия userId=\(currentSession?.user.id.uuidString ?? "?"), пропускаем signInAnonymously")
            // authStateChanges в AuthManager сам обработает .passwordRecovery если нужно
        } else {
            // Нет сессии или анонимная — делаем обычный anonymous sign-in
            do {
                try await SupabaseClient.shared.client.auth.signInAnonymously()
                print("✅ Anonymous sign-in успешен")
            } catch {
                print("⚠️ Anonymous sign-in failed: \(error.localizedDescription)")
            }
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
                print("✅ Пользователь зарегистрирован — доступ разрешён")
                await MainActor.run {
                    pairSession.pairId = savedPairId
                    pairSession.isConnected = true
                    pairSession.partnerConnected = partnerConnected
                }
                // Загружаем пару из БД — это обновит partnerDeviceId
                await pairState.load()
                // Обновляем partnerDeviceId в eventsViewModel
                await MainActor.run {
                    eventsViewModel.refreshPartnerDeviceId()
                }
                // Загружаем события
                await eventsViewModel.loadEvents()
                await MainActor.run {
                    isCheckingPair = false
                    appReady = true
                }
                return
            } else {
                print("⚠️ isConnected=false, сбрасываем данные")
                await MainActor.run {
                    pairSession.clear()
                    isCheckingPair = false
                    appReady = true
                }
                return
            }
        }

        // 3. Если пары нет локально - нужно загрузить через PairSetupScreen
        await MainActor.run {
            isCheckingPair = false
            appReady = true
        }
    }
}
