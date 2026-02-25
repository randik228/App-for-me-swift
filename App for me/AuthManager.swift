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
    static let showResetPasswordNotification = Notification.Name("AuthManager.showResetPassword")

    @Published var showResetPasswordScreen: Bool = false {
        didSet {
            print("🔐 showResetPasswordScreen = \(showResetPasswordScreen)")
        }
    }
    @Published var isLoading = false
    @Published var error: String?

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

    // MARK: - Sign Up + Link

    func signUpAndLink(email: String, password: String) async throws {
        print("🔐 AuthManager.signUpAndLink: email=\(email)")
        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            let session = try await supabase.auth.signUp(email: email, password: password)
            let authUserId = session.user.id.uuidString
            print("✅ signUp OK: authUserId=\(authUserId)")

            let deviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
            let localAppUserId = UserDefaults.standard.string(forKey: "pair_user_id") ?? ""

            // Привязываем тихо — ошибки unique violation игнорируем
            try? await linkAuthToLocalAppUser(
                localAppUserId: localAppUserId,
                authUserId: authUserId,
                deviceId: deviceId
            )

            linkedEmail = email
            isLinked = true
            UserDefaults.standard.set(email, forKey: "auth_linked_email")
            UserDefaults.standard.set(true, forKey: "auth_is_linked")
            print("✅ Аккаунт привязан: \(email)")

        } catch {
            let msg = error.localizedDescription
            self.error = msg
            print("❌ signUpAndLink error: \(msg)")
            throw error
        }
    }

    // MARK: - Sign In

    func signIn(email: String, password: String) async throws {
        print("🔐 AuthManager.signIn: email=\(email)")
        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            let session = try await supabase.auth.signIn(email: email, password: password)
            let authUserId = session.user.id.uuidString
            print("✅ signIn OK: authUserId=\(authUserId)")

            let deviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
            let localAppUserId = UserDefaults.standard.string(forKey: "pair_user_id") ?? ""

            // Привязываем тихо — ошибки unique violation игнорируем
            try? await linkAuthToLocalAppUser(
                localAppUserId: localAppUserId,
                authUserId: authUserId,
                deviceId: deviceId
            )

            linkedEmail = email
            isLinked = true
            UserDefaults.standard.set(email, forKey: "auth_linked_email")
            UserDefaults.standard.set(true, forKey: "auth_is_linked")
            print("✅ Вход выполнен: \(email)")

        } catch {
            let msg = error.localizedDescription
            self.error = msg
            print("❌ signIn error: \(msg)")
            throw error
        }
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
        do {
            try await supabase.auth.signOut()
            linkedEmail = nil
            isLinked = false
            UserDefaults.standard.removeObject(forKey: "auth_linked_email")
            UserDefaults.standard.set(false, forKey: "auth_is_linked")
            print("✅ signOut выполнен")
        } catch {
            print("❌ signOut error: \(error.localizedDescription)")
        }
    }

    // MARK: - Link auth to local app_users record

    func linkAuthToLocalAppUser(localAppUserId: String, authUserId: String, deviceId: String) async throws {
        print("🔗 AuthManager.linkAuthToLocalAppUser: appUserId=\(localAppUserId), authUserId=\(authUserId)")

        guard !localAppUserId.isEmpty else {
            print("⚠️ localAppUserId пустой — пропускаем привязку")
            return
        }

        // Сначала проверяем — может auth_user_id уже привязан к этой записи
        var checkComps = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"),
            resolvingAgainstBaseURL: false
        )!
        checkComps.queryItems = [
            URLQueryItem(name: "select", value: "id,auth_user_id"),
            URLQueryItem(name: "id", value: "eq.\(localAppUserId)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        var checkReq = URLRequest(url: checkComps.url!)
        checkReq.httpMethod = "GET"
        checkReq.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        checkReq.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        checkReq.timeoutInterval = 10

        if let (checkData, _) = try? await URLSession.shared.data(for: checkReq),
           let json = try? JSONSerialization.jsonObject(with: checkData) as? [[String: Any]],
           let existing = json.first,
           let existingAuthId = existing["auth_user_id"] as? String {
            if existingAuthId.lowercased() == authUserId.lowercased() {
                print("✅ linkAuthToLocalAppUser: auth_user_id уже привязан, пропускаем")
                return
            }
        }

        // Обновляем auth_user_id — только если поле ещё пустое (IS NULL)
        // Это предотвращает конфликт unique constraint при повторных вызовах
        var comps = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(localAppUserId)"),
            URLQueryItem(name: "auth_user_id", value: "is.null")  // только если ещё не привязан
        ]

        var req = URLRequest(url: comps.url!)
        req.httpMethod = "PATCH"
        var cleanBody: [String: String] = ["auth_user_id": authUserId]
        if !deviceId.isEmpty { cleanBody["device_id"] = deviceId }

        req.httpBody = try JSONSerialization.data(withJSONObject: cleanBody)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        req.timeoutInterval = 15

        print("📡 linkAuthToLocalAppUser: PATCH /app_users?id=eq.\(localAppUserId)")
        let (data, response) = try await URLSession.shared.data(for: req)

        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body2 = String(data: data, encoding: .utf8) ?? ""
        print("📥 linkAuthToLocalAppUser: HTTP \(statusCode), body=\(body2)")

        guard (200..<300).contains(statusCode) else {
            // 23505 = unique violation — auth_user_id уже занят, это нормально
            if body2.contains("23505") || body2.contains("duplicate key") {
                print("✅ linkAuthToLocalAppUser: auth_user_id уже существует — ок, пропускаем")
                return  // тихо игнорируем, НЕ бросаем ошибку
            }
            // Любая другая ошибка — тоже логируем но не показываем пользователю
            print("⚠️ linkAuthToLocalAppUser: HTTP \(statusCode) — \(body2), продолжаем")
            return
        }
        print("✅ auth_user_id привязан к app_users")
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
