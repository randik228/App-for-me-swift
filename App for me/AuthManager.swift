import Foundation
import SwiftUI
import Supabase
import Combine

// MARK: - AuthManager

@MainActor
final class AuthManager: ObservableObject {

    static let shared = AuthManager()
    private init() {
        // Слушаем изменения состояния аутентификации
        Task { await self.listenAuthStateChanges() }
    }

    // MARK: - Published state

    @Published var linkedEmail: String? = UserDefaults.standard.string(forKey: "auth_linked_email")
    @Published var isLinked: Bool = UserDefaults.standard.bool(forKey: "auth_is_linked")
    // Публикуем уведомление вместо @Published флага — SwiftUI binding не может сбросить его
    static let restoreDataNotification = Notification.Name("AuthManager.restoreData")
    static let showResetPasswordNotification = Notification.Name("AuthManager.showResetPassword")

    @Published var showResetPasswordScreen: Bool = false {
        didSet {
            print("🔐 showResetPasswordScreen = \(showResetPasswordScreen)")
        }
    }
    @Published var isLoading = false
    @Published var error: String?
    // Флаг что идёт выход — блокирует восстановление данных
    @Published var isSigningOut = false

    // Deep link URL для восстановления пароля
    var pendingRecoveryURL: URL?
    // Флаг что мы ждём recovery сессию (установлен при получении deep link)
    private var isAwaitingRecovery = false
    // Флаг что recovery сессия была установлена (защита от случайного .signedIn)
    private var recoverySessionEstablished = false

    // MARK: - Supabase client shortcut

    private var supabase: Supabase.SupabaseClient { SupabaseClient.shared.client }

    private let SUPABASE_URL = URL(string: "https://koyqeszgpnczmluqbueo.supabase.co")!
    private let SUPABASE_ANON_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImtveXFlc3pncG5jem1sdXFidWVvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjQ2NTU0NTEsImV4cCI6MjA4MDIzMTQ1MX0.J8TCpcbbvET9xifPEHaLlE-fazQiK5XQokXS_niPb7c"

    // MARK: - Auth state listener

    /// Слушаем события от Supabase Auth — особенно .passwordRecovery
    private func listenAuthStateChanges() async {
        for await (event, session) in supabase.auth.authStateChanges {
            print("🔐 authStateChange: event=\(event), isAwaitingRecovery=\(isAwaitingRecovery)")
            switch event {
            case .passwordRecovery:
                print("🔐 .passwordRecovery → постим уведомление showResetPassword")
                isAwaitingRecovery = false
                showResetPasswordScreen = true
                NotificationCenter.default.post(name: AuthManager.showResetPasswordNotification, object: nil)

            case .signedIn:
                // Если идёт recovery процесс — НЕ обрабатываем как обычный вход
                if isAwaitingRecovery || recoverySessionEstablished {
                    print("🔐 .signedIn во время/после recovery — игнорируем как обычный вход")
                    isAwaitingRecovery = false
                    break
                }
                // Проверяем что это реальный вход через email+password
                guard let user = session?.user,
                      let email = user.email,
                      !email.isEmpty,
                      !(user.isAnonymous) else {
                    print("🔐 .signedIn — анонимная сессия или нет email, isLinked не меняем")
                    break
                }
                print("🔐 .signedIn email=\(email) — обновляем isLinked")
                linkedEmail = email
                isLinked = true
                UserDefaults.standard.set(email, forKey: "auth_linked_email")
                UserDefaults.standard.set(true, forKey: "auth_is_linked")

            case .signedOut:
                break

            default:
                break
            }
        }
    }

    // MARK: - Диалоги привязки
    @Published var showLinkCurrentDataDialog = false   // "Данных нет — привязать текущие?"
    @Published var showConflictDialog = false          // "Устройство привязано к другому аккаунту"
    @Published var pendingAuthUserId: String = ""      // authUserId ожидающий привязки

    // MARK: - Sign Up + Link

    func signUpAndLink(email: String, password: String) async throws {
        print("🔐 AuthManager.signUpAndLink: email=\(email)")
        isLoading = true
        error = nil
        defer { isLoading = false }

        // Валидация
        guard email.contains("@"), email.contains(".") else {
            let msg = "Введите корректный email"
            self.error = msg
            throw NSError(domain: "Auth", code: 0, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        guard password.count >= 6 else {
            let msg = "Пароль должен быть не менее 6 символов"
            self.error = msg
            throw NSError(domain: "Auth", code: 0, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        do {
            let session = try await supabase.auth.signUp(email: email, password: password)
            let authUserId = session.user.id.uuidString.lowercased()
            print("✅ signUp OK: authUserId=\(authUserId)")

            let deviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
            let localAppUserId = UserDefaults.standard.string(forKey: "pair_user_id") ?? ""
            print("🔗 signUpAndLink: deviceId=\(deviceId.isEmpty ? "ПУСТОЙ!" : deviceId), localAppUserId=\(localAppUserId)")

            try? await linkAuthToLocalAppUser(
                localAppUserId: localAppUserId,
                authUserId: authUserId,
                deviceId: deviceId
            )

            linkedEmail = email
            isLinked = true
            UserDefaults.standard.set(email, forKey: "auth_linked_email")
            UserDefaults.standard.set(true, forKey: "auth_is_linked")
            UserDefaults.standard.set(authUserId, forKey: "auth_user_id_linked")
            print("✅ Аккаунт зарегистрирован и привязан: \(email)")

        } catch {
            let msg = error.localizedDescription
            self.error = msg
            print("❌ signUpAndLink error: \(msg)")
            throw error
        }
    }

    // MARK: - Sign In + Restore

    func signIn(email: String, password: String) async throws {
        print("🔐 AuthManager.signIn: email=\(email)")
        isLoading = true
        error = nil
        defer { isLoading = false }

        guard email.contains("@") else {
            let msg = "Введите корректный email"
            self.error = msg
            throw NSError(domain: "Auth", code: 0, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        do {
            let session = try await supabase.auth.signIn(email: email, password: password)
            let authUserId = session.user.id.uuidString.lowercased()
            print("✅ signIn OK: authUserId=\(authUserId)")

            // Шаг 1: ищем данные по auth_user_id в БД
            let existingUser = try? await fetchAppUserByAuthId(authUserId: authUserId)

            if let existing = existingUser {
                // Нашли пользователя — восстанавливаем его данные
                print("✅ signIn: найден пользователь appUserId=\(existing.id), deviceId=\(existing.deviceId ?? "nil")")
                await restoreUserData(from: existing, authUserId: authUserId, email: email)
            } else {
                // Пользователя не найдено по auth_user_id
                let deviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
                let localLinkedAuthId = UserDefaults.standard.string(forKey: "auth_user_id_linked") ?? ""

                linkedEmail = email
                isLinked = true
                UserDefaults.standard.set(email, forKey: "auth_linked_email")
                UserDefaults.standard.set(true, forKey: "auth_is_linked")
                pendingAuthUserId = authUserId

                if !localLinkedAuthId.isEmpty && localLinkedAuthId.lowercased() != authUserId {
                    // Локальные данные привязаны к ДРУГОМУ аккаунту — конфликт
                    print("⚠️ signIn: конфликт — локальные данные уже привязаны к другому auth_user_id=\(localLinkedAuthId)")
                    showConflictDialog = true
                } else if !deviceId.isEmpty {
                    // Есть устройство — предлагаем привязать
                    print("⚠️ signIn: данных для authUserId не найдено — предлагаем привязать (deviceId=\(deviceId))")
                    showLinkCurrentDataDialog = true
                } else {
                    // Нет ни deviceId ни данных — просто сохраняем
                    print("⚠️ signIn: нет deviceId, просто сохраняем authUserId")
                    UserDefaults.standard.set(authUserId, forKey: "auth_user_id_linked")
                }
            }

            print("✅ Вход выполнен: \(email)")

        } catch {
            let msg = error.localizedDescription
            self.error = msg
            print("❌ signIn error: \(msg)")
            throw error
        }
    }

    // Пользователь нажал "Привязать" в диалоге
    func confirmLinkCurrentData() async {
        let deviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
        let localAppUserId = UserDefaults.standard.string(forKey: "pair_user_id") ?? ""
        print("🔗 confirmLinkCurrentData: deviceId=\(deviceId), authUserId=\(pendingAuthUserId)")

        guard !deviceId.isEmpty || !localAppUserId.isEmpty else {
            print("❌ confirmLinkCurrentData: и deviceId и localAppUserId пустые!")
            self.error = "Не найден идентификатор устройства."
            showLinkCurrentDataDialog = false
            return
        }

        do {
            try await linkAuthToLocalAppUser(
                localAppUserId: localAppUserId,
                authUserId: pendingAuthUserId,
                deviceId: deviceId
            )
            print("✅ confirmLinkCurrentData: привязка выполнена")
        } catch {
            print("❌ confirmLinkCurrentData: ошибка — \(error.localizedDescription)")
            self.error = error.localizedDescription
        }
        showLinkCurrentDataDialog = false
    }

    // Пользователь нажал "Отмена" в диалоге привязки
    func cancelLinkCurrentData() {
        print("🔗 cancelLinkCurrentData: остаёмся в гостевом режиме")
        showLinkCurrentDataDialog = false
        // Аккаунт залогинен но не привязан к локальным данным
    }

    // MARK: - Public fetch (для initializeApp)
    func fetchAppUserByAuthIdPublic(authUserId: String) async throws -> AppUserRecord? {
        return try await fetchAppUserByAuthId(authUserId: authUserId)
    }

    // MARK: - Fetch app_user by auth_user_id

    struct AppUserRecord {
        let id: String
        let deviceId: String?
        let role: String?
        var pairId: String?         // заполняется отдельным запросом к pairs
        var partnerDeviceId: String? // заполняется из pairs
        var inviteCode: String?
        var partnerConnected: Bool = false
    }

    private func fetchAppUserByAuthId(authUserId: String) async throws -> AppUserRecord? {
        print("🔍 fetchAppUserByAuthId: authUserId=\(authUserId)")
        var comps = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [
            URLQueryItem(name: "select", value: "id,device_id,role"),
            URLQueryItem(name: "auth_user_id", value: "eq.\(authUserId)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "GET"
        req.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 10

        let (data, response) = try await URLSession.shared.data(for: req)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = String(data: data, encoding: .utf8) ?? ""
        print("📥 fetchAppUserByAuthId: HTTP \(statusCode), body=\(body)")

        guard statusCode == 200,
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = arr.first else {
            return nil
        }

        var record = AppUserRecord(
            id: first["id"] as? String ?? "",
            deviceId: first["device_id"] as? String,
            role: first["role"] as? String
        )

        // Загружаем пару по userId из таблицы pairs
        // Ищем по обоим ID: app_users.id и auth_user_id
        if let pair = try? await fetchPairByUserId(userId: record.id, authUserId: authUserId) {
            record.pairId = pair["id"] as? String
            record.inviteCode = pair["invite_code"] as? String
            let ownerDeviceId = pair["owner_device_id"] as? String ?? ""
            let partnerDeviceId = pair["partner_device_id"] as? String
            let myDeviceId = record.deviceId ?? ""

            // Определяем кто партнёр
            if ownerDeviceId == myDeviceId {
                record.partnerDeviceId = partnerDeviceId
            } else {
                record.partnerDeviceId = ownerDeviceId
            }
            record.partnerConnected = partnerDeviceId != nil && !(partnerDeviceId?.isEmpty ?? true)
            print("✅ fetchAppUserByAuthId: пара найдена id=\(record.pairId ?? "nil"), partnerConnected=\(record.partnerConnected)")
        } else {
            print("⚠️ fetchAppUserByAuthId: пара не найдена для userId=\(record.id)")
        }

        return record
    }

    // Ищем пару где userId = owner_user_id OR partner_user_id
    // Проверяем оба ID: app_users.id и auth.user.id
    private func fetchPairByUserId(userId: String, authUserId: String? = nil) async throws -> [String: Any]? {
        print("🔍 fetchPairByUserId: userId=\(userId), authUserId=\(authUserId ?? "nil")")

        // Список всех ID которые нужно проверить
        var idsToCheck = [userId]
        if let authId = authUserId, authId != userId {
            idsToCheck.append(authId)
        }

        for idToCheck in idsToCheck {
            for field in ["owner_user_id", "partner_user_id"] {
                var comps = URLComponents(
                    url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
                    resolvingAgainstBaseURL: false
                )!
                comps.queryItems = [
                    URLQueryItem(name: "select", value: "id,invite_code,owner_user_id,partner_user_id,owner_device_id,partner_device_id,activated_at"),
                    URLQueryItem(name: field, value: "eq.\(idToCheck)"),
                    URLQueryItem(name: "limit", value: "1")
                ]
                var req = URLRequest(url: comps.url!)
                req.httpMethod = "GET"
                req.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
                req.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
                req.timeoutInterval = 10

                let (data, response) = try await URLSession.shared.data(for: req)
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                let body = String(data: data, encoding: .utf8) ?? ""
                print("📥 fetchPairByUserId (\(field), id=\(idToCheck)): HTTP \(statusCode), body=\(body.prefix(200))")

                if statusCode == 200,
                   let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                   let first = arr.first {
                    print("✅ fetchPairByUserId: пара найдена через \(field)=\(idToCheck)")
                    return first
                }
            }
        }
        return nil
    }

    // MARK: - Restore user data after sign in

    private func restoreUserData(from user: AppUserRecord, authUserId: String, email: String) async {
        print("🔄 restoreUserData: appUserId=\(user.id), pairId=\(user.pairId ?? "nil"), partnerConnected=\(user.partnerConnected)")
        let defaults = UserDefaults.standard

        // Сохраняем app_user_id
        if !user.id.isEmpty {
            defaults.set(user.id, forKey: "pair_user_id")
            print("✅ restoreUserData: pair_user_id=\(user.id)")
        }

        // Сохраняем роль / пол
        if let role = user.role, !role.isEmpty {
            defaults.set(role, forKey: "pair_selected_gender")
            defaults.set(role, forKey: "selected_gender")
            print("✅ restoreUserData: role=\(role)")
        }

        // Сохраняем пару
        if let pairId = user.pairId, !pairId.isEmpty {
            defaults.set(pairId, forKey: "pair_id")
            defaults.set(true, forKey: "pair_is_connected")
            print("✅ restoreUserData: pair_id=\(pairId)")

            // Сохраняем partnerDeviceId
            if let partnerDeviceId = user.partnerDeviceId, !partnerDeviceId.isEmpty {
                defaults.set(partnerDeviceId, forKey: "pair_partner_device_id")
                print("✅ restoreUserData: partnerDeviceId=\(partnerDeviceId)")
            }

            // Сохраняем partnerConnected
            defaults.set(user.partnerConnected, forKey: "pair_partner_connected")
            print("✅ restoreUserData: partnerConnected=\(user.partnerConnected)")
        }

        // Сохраняем auth данные
        defaults.set(authUserId, forKey: "auth_user_id_linked")
        defaults.set(email, forKey: "auth_linked_email")
        defaults.set(true, forKey: "auth_is_linked")
        linkedEmail = email
        isLinked = true

        print("✅ restoreUserData: всё восстановлено.")
        // Уведомляем LoveControlCenterApp чтобы перезагрузил стейт без физического перезапуска
        NotificationCenter.default.post(name: AuthManager.restoreDataNotification, object: nil)
    }

    // MARK: - Reset Password (отправка письма)

    func resetPassword(email: String) async throws {
        print("🔐 AuthManager.resetPassword: email=\(email)")
        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            try await supabase.auth.resetPasswordForEmail(
                email,
                redirectTo: URL(string: "lovecontrol://auth-callback")
            )
            print("✅ Письмо для сброса пароля отправлено на \(email)")
        } catch {
            let msg = error.localizedDescription
            self.error = msg
            print("❌ resetPassword error: \(msg)")
            throw error
        }
    }

    // MARK: - Handle Recovery URL (deep link)

    func handleRecoveryURL(_ url: URL) {
        print("🔗 AuthManager.handleRecoveryURL: \(url)")

        // Сразу проверяем — нет ли ошибки в URL (otp_expired, access_denied и т.д.)
        let urlString = url.absoluteString
        if urlString.contains("error=") || urlString.contains("error_code=") {
            let errorDesc = url.queryParameter("error_description") ?? "Ссылка недействительна"
            let readableError = errorDesc.replacingOccurrences(of: "+", with: " ")
                .removingPercentEncoding ?? errorDesc

            print("❌ handleRecoveryURL: ошибка в URL — \(readableError)")

            // Показываем alert с ошибкой пользователю
            self.recoveryURLError = readableError
            self.showRecoveryURLError = true
            return  // НЕ открываем экран сброса пароля
        }

        // URL чистый — устанавливаем сессию и открываем экран
        pendingRecoveryURL = url
        isAwaitingRecovery = true

        Task {
            do {
                try await supabase.auth.session(from: url)
                print("✅ handleRecoveryURL: session(from:) выполнен")
                isAwaitingRecovery = false
                recoverySessionEstablished = true
                showResetPasswordScreen = true
                print("🔐 handleRecoveryURL: showResetPasswordScreen = true")
                NotificationCenter.default.post(name: AuthManager.showResetPasswordNotification, object: nil)
            } catch {
                isAwaitingRecovery = false
                recoverySessionEstablished = false
                let msg = error.localizedDescription
                print("❌ handleRecoveryURL session(from:) error: \(error)")
                self.recoveryURLError = "Не удалось открыть ссылку: \(msg)"
                self.showRecoveryURLError = true
            }
        }
    }

    // MARK: - Recovery URL error state
    @Published var showRecoveryURLError = false
    @Published var recoveryURLError: String = ""

    // MARK: - Update Password (после сброса)

    func updatePassword(newPassword: String) async throws {
        print("🔐 AuthManager.updatePassword")
        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            try await supabase.auth.update(user: UserAttributes(password: newPassword))
            print("✅ Пароль успешно обновлён")
            recoverySessionEstablished = false  // сбрасываем флаг recovery
        } catch {
            let msg = error.localizedDescription
            self.error = msg
            print("❌ updatePassword error: \(msg)")
            throw error
        }
    }

    // MARK: - Sign Out

    func signOut() async {
        print("🔐 AuthManager.signOut")
        isSigningOut = true
        do {
            try await supabase.auth.signOut()
        } catch {
            print("❌ signOut error: \(error.localizedDescription)")
        }
        linkedEmail = nil
        isLinked = false
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "auth_linked_email")
        defaults.set(false, forKey: "auth_is_linked")
        defaults.removeObject(forKey: "auth_user_id_linked")
        print("✅ signOut выполнен")

        // Сразу делаем анонимный вход
        do {
            try await supabase.auth.signInAnonymously()
            print("✅ signOut: новая анонимная сессия создана")
        } catch {
            print("⚠️ signOut: не удалось создать анонимную сессию — \(error.localizedDescription)")
        }
        isSigningOut = false
    }

    // MARK: - Link auth to local app_users record

    func linkAuthToLocalAppUser(localAppUserId: String, authUserId: String, deviceId: String) async throws {
        print("🔗 linkAuthToLocalAppUser: authUserId=\(authUserId), deviceId=\(deviceId), appUserId=\(localAppUserId)")

        guard !authUserId.isEmpty else {
            print("❌ linkAuthToLocalAppUser: authUserId пустой")
            return
        }

        // Определяем по чему делать PATCH — предпочитаем device_id (он надёжнее)
        let filterKey: String
        let filterValue: String

        if !deviceId.isEmpty {
            filterKey = "device_id"
            filterValue = deviceId
            print("🔗 linkAuthToLocalAppUser: используем device_id=\(deviceId) для PATCH")
        } else if !localAppUserId.isEmpty {
            filterKey = "id"
            filterValue = localAppUserId
            print("🔗 linkAuthToLocalAppUser: используем id=\(localAppUserId) для PATCH")
        } else {
            print("❌ linkAuthToLocalAppUser: и deviceId и localAppUserId пустые — привязка невозможна")
            throw NSError(domain: "Auth", code: 0,
                userInfo: [NSLocalizedDescriptionKey: "Не найден идентификатор устройства. Попробуй перезапустить приложение."])
        }

        var comps = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [
            URLQueryItem(name: filterKey, value: "eq.\(filterValue)")
        ]

        let body: [String: String] = ["auth_user_id": authUserId]
        print("📤 linkAuthToLocalAppUser body: \(body)")

        var req = URLRequest(url: comps.url!)
        req.httpMethod = "PATCH"
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.timeoutInterval = 15

        print("📡 linkAuthToLocalAppUser: PATCH /app_users?\(filterKey)=eq.\(filterValue)")
        let (data, response) = try await URLSession.shared.data(for: req)

        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let responseBody = String(data: data, encoding: .utf8) ?? ""
        print("📥 linkAuthToLocalAppUser: HTTP \(statusCode), body=\(responseBody)")

        if responseBody == "[]" || responseBody == "" {
            print("⚠️ linkAuthToLocalAppUser: пустой ответ — запись с \(filterKey)=\(filterValue) НЕ НАЙДЕНА в app_users!")
            throw NSError(domain: "Auth", code: 0,
                userInfo: [NSLocalizedDescriptionKey: "Пользователь не найден в базе. Попробуй пересоздать пару."])
        }

        guard (200..<300).contains(statusCode) else {
            if responseBody.contains("23505") {
                // auth_user_id уже занят другой записью
                print("⚠️ linkAuthToLocalAppUser: 23505 — auth_user_id=\(authUserId) уже занят другой записью")
                // Обновляем локальный ключ чтобы в следующий раз не пытаться повторно
                UserDefaults.standard.set(authUserId, forKey: "auth_user_id_linked")
                return
            }
            print("❌ linkAuthToLocalAppUser: HTTP \(statusCode) — \(responseBody)")
            throw NSError(domain: "Auth", code: statusCode,
                userInfo: [NSLocalizedDescriptionKey: responseBody])
        }

        // Парсим ответ — обновляем pair_user_id если получили id
        if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
           let first = arr.first,
           let updatedId = first["id"] as? String {
            UserDefaults.standard.set(updatedId, forKey: "pair_user_id")
            print("✅ linkAuthToLocalAppUser: pair_user_id обновлён до \(updatedId)")
        }

        UserDefaults.standard.set(authUserId, forKey: "auth_user_id_linked")
        print("✅ linkAuthToLocalAppUser: auth_user_id=\(authUserId) успешно привязан")
    }
}

// MARK: - URL helper

private extension URL {
    /// Парсит query параметры из query string И из fragment (#...) — Supabase кладёт ошибки в оба места
    func queryParameter(_ name: String) -> String? {
        // 1. Обычный query string (?key=value)
        if let comps = URLComponents(url: self, resolvingAgainstBaseURL: false),
           let item = comps.queryItems?.first(where: { $0.name == name }) {
            return item.value
        }
        // 2. Fragment (#key=value) — Supabase error redirect
        if let fragment = self.fragment {
            let pairs = fragment.components(separatedBy: "&")
            for pair in pairs {
                let kv = pair.components(separatedBy: "=")
                if kv.count == 2, kv[0] == name {
                    return kv[1].removingPercentEncoding?
                        .replacingOccurrences(of: "+", with: " ")
                }
            }
        }
        return nil
    }
}
