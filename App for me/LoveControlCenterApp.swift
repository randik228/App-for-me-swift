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
                .onReceive(NotificationCenter.default.publisher(
                    for: AuthManager.restoreDataNotification)
                ) { _ in
                    guard !authManager.isSigningOut else {
                        print("🔄 restoreDataNotification: игнорируем — идёт signOut")
                        return
                    }
                    print("🔄 LoveControlCenterApp: restoreDataNotification — перезагружаем стейт")
                    Task {
                        await MainActor.run {
                            isCheckingPair = true
                            appReady = false
                        }
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        await reinitializeFromDefaults()
                    }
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
        guard !authManager.isSigningOut else {
            print("⚠️ initializeApp: пропускаем — идёт signOut")
            return
        }
        let defaults = UserDefaults.standard

        // 1. Проверяем текущую сессию ПЕРЕД любыми действиями
        let currentSession = try? await SupabaseClient.shared.client.auth.session
        let hasRealSession = currentSession != nil && !(currentSession?.user.isAnonymous ?? true)

        if hasRealSession {
            let authUserId = currentSession?.user.id.uuidString.lowercased() ?? ""
            print("ℹ️ initializeApp: есть реальная сессия authUserId=\(authUserId), пропускаем signInAnonymously")

            // Если есть локальный pair_user_id — пробуем привязать auth_user_id к нему
            let localAppUserId = defaults.string(forKey: "pair_user_id") ?? ""
            let alreadyLinked = defaults.string(forKey: "auth_user_id_linked") ?? ""

            if !localAppUserId.isEmpty && !authUserId.isEmpty && alreadyLinked != authUserId {
                print("🔗 initializeApp: привязываем authUserId к localAppUserId=\(localAppUserId)")
                let deviceId = defaults.string(forKey: "deviceId") ?? ""
                try? await AuthManager.shared.linkAuthToLocalAppUser(
                    localAppUserId: localAppUserId,
                    authUserId: authUserId,
                    deviceId: deviceId
                )
            }

            // Пробуем восстановить данные по auth_user_id если pairId ещё не сохранён
            let savedPairId = defaults.string(forKey: "pair_id") ?? ""
            if savedPairId.isEmpty && !authUserId.isEmpty {
                print("🔄 initializeApp: pairId нет локально — ищем по authUserId в БД")
                if let record = try? await AuthManager.shared.fetchAppUserByAuthIdPublic(authUserId: authUserId) {
                    print("✅ initializeApp: найден appUser=\(record.id), pairId=\(record.pairId ?? "nil"), role=\(record.role ?? "nil")")
                    // Сохраняем role/gender
                    if let role = record.role, !role.isEmpty {
                        defaults.set(role, forKey: "pair_selected_gender")
                        defaults.set(role, forKey: "selected_gender")
                        await MainActor.run { pairSession.selectedGender = role }
                        print("✅ initializeApp: selectedGender=\(role)")
                    }
                    // Сохраняем userId
                    defaults.set(record.id, forKey: "pair_user_id")
                    await MainActor.run { pairSession.userId = record.id }
                    // Сохраняем пару если нашли
                    if let pairId = record.pairId, !pairId.isEmpty {
                        defaults.set(pairId, forKey: "pair_id")
                        defaults.set(true, forKey: "pair_is_connected")
                        if let partnerDeviceId = record.partnerDeviceId {
                            defaults.set(partnerDeviceId, forKey: "pair_partner_device_id")
                        }
                        defaults.set(record.partnerConnected, forKey: "pair_partner_connected")
                    }
                }
            }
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
                await pairState.load()
                await MainActor.run {
                    eventsViewModel.refreshPartnerDeviceId()
                }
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

        // 3. Если пары нет локально — показываем onboarding
        await MainActor.run {
            isCheckingPair = false
            appReady = true
        }
    }

    /// Перезагружает стейт приложения из UserDefaults — без повторного auth
    /// Вызывается после restoreUserData при входе с нового устройства
    private func reinitializeFromDefaults() async {
        guard !authManager.isSigningOut else {
            print("⚠️ reinitializeFromDefaults: пропускаем — идёт signOut")
            return
        }
        let defaults = UserDefaults.standard
        print("🔄 reinitializeFromDefaults: начало")

        var savedPairId = defaults.string(forKey: "pair_id") ?? ""
        var isConnected = defaults.bool(forKey: "pair_is_connected")
        var partnerConnected = defaults.bool(forKey: "pair_partner_connected")
        let savedUserId = defaults.string(forKey: "pair_user_id") ?? ""
        var savedGender = defaults.string(forKey: "pair_selected_gender")
            ?? defaults.string(forKey: "selected_gender") ?? ""

        print("🔄 reinitializeFromDefaults: pairId=\(savedPairId), gender=\(savedGender), isConnected=\(isConnected), userId=\(savedUserId)")

        // Если пара не найдена локально — ищем в БД по auth_user_id
        if savedPairId.isEmpty {
            if let authUserId = try? await SupabaseClient.shared.client.auth.session.user.id.uuidString.lowercased(),
               !authUserId.isEmpty {
                print("🔄 reinitializeFromDefaults: pairId пустой — ищем по authUserId=\(authUserId)")
                if let record = try? await AuthManager.shared.fetchAppUserByAuthIdPublic(authUserId: authUserId) {
                    print("✅ reinitializeFromDefaults: найден appUser=\(record.id), pairId=\(record.pairId ?? "nil"), role=\(record.role ?? "nil")")

                    // Обновляем локальные переменные
                    if let role = record.role, !role.isEmpty {
                        savedGender = role
                        defaults.set(role, forKey: "pair_selected_gender")
                        defaults.set(role, forKey: "selected_gender")
                    }
                    defaults.set(record.id, forKey: "pair_user_id")

                    if let pairId = record.pairId, !pairId.isEmpty {
                        savedPairId = pairId
                        isConnected = true
                        partnerConnected = record.partnerConnected
                        defaults.set(pairId, forKey: "pair_id")
                        defaults.set(true, forKey: "pair_is_connected")
                        defaults.set(record.partnerConnected, forKey: "pair_partner_connected")
                        if let partnerDeviceId = record.partnerDeviceId {
                            defaults.set(partnerDeviceId, forKey: "pair_partner_device_id")
                        }
                    }
                }
            }
        }

        // Устанавливаем гендер и userId СРАЗУ
        await MainActor.run {
            if !savedGender.isEmpty {
                pairSession.selectedGender = savedGender
                print("✅ reinitializeFromDefaults: selectedGender=\(savedGender)")
            }
            let uid = defaults.string(forKey: "pair_user_id") ?? ""
            if !uid.isEmpty { pairSession.userId = uid }
        }

        if !savedPairId.isEmpty && isConnected {
            await MainActor.run {
                pairSession.pairId = savedPairId
                pairSession.isConnected = true
                pairSession.partnerConnected = partnerConnected
            }
            await pairState.load()
            await MainActor.run { eventsViewModel.refreshPartnerDeviceId() }
            await eventsViewModel.loadEvents()
            await MainActor.run {
                isCheckingPair = false
                appReady = true
            }
            print("✅ reinitializeFromDefaults: пара загружена → приложение")
        } else if !savedGender.isEmpty {
            await MainActor.run {
                isCheckingPair = false
                appReady = true
            }
            print("✅ reinitializeFromDefaults: гендер есть, пары нет → PairSetupScreen")
        } else {
            await MainActor.run {
                isCheckingPair = false
                appReady = true
            }
            print("⚠️ reinitializeFromDefaults: нет данных → PairGenderSelectionScreen")
        }
    }
}
