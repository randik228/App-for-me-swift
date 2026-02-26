import Foundation

// MARK: - DTO Models

public struct AppUserDTO: Identifiable, Codable {
    public let id: String
    public let deviceId: String
    public let role: String?
    public let createdAt: Date?
    
    enum CodingKeys: String, CodingKey {
        case id
        case deviceId = "device_id"
        case role
        case createdAt = "created_at"
    }
}

public struct PairDTO: Identifiable, Codable {
    public let id: String
    public let inviteCode: String?
    public let ownerUserId: String?
    public let ownerDeviceId: String?
    public let partnerUserId: String?
    public let partnerDeviceId: String?
    public let activatedAt: Date?
    public let createdAt: Date?
    
    enum CodingKeys: String, CodingKey {
        case id
        case inviteCode = "invite_code"
        case ownerUserId = "owner_user_id"
        case ownerDeviceId = "owner_device_id"
        case partnerUserId = "partner_user_id"
        case partnerDeviceId = "partner_device_id"
        case activatedAt = "activated_at"
        case createdAt = "created_at"
    }
}

// MARK: - PairService - Полная реализация

class PairService {
    static let shared = PairService()
    private init() {}
    
    private let jsonDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        // НЕ конвертируем ключи - Supabase уже возвращает snake_case!
        // decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
    
    private let SUPABASE_URL = URL(string: "https://koyqeszgpnczmluqbueo.supabase.co")!
    private let SUPABASE_ANON_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImtveXFlc3pncG5jem1sdXFidWVvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjQ2NTU0NTEsImV4cCI6MjA4MDIzMTQ1MX0.J8TCpcbbvET9xifPEHaLlE-fazQiK5XQokXS_niPb7c"
    
    // MARK: - app_users (UPSERT by device_id)
    
    /// Создать или обновить пользователя в app_users
    /// - Ищет/создает по device_id (уникален на устройство)
    /// - role: "boy" или "girl" (CHECK constraint в БД)
    /// - Возвращает AppUserDTO с id (это auth.users.id)
    func upsertAppUser(userId: String, deviceId: String, role: String = "boy") async throws -> AppUserDTO {
        print("🔗 PairService.upsertAppUser: userId=\(userId), deviceId=\(deviceId), role=\(role)")
        
        // Валидация роли
        guard role == "boy" || role == "girl" else {
            throw NSError(domain: "PairService", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Роль должна быть 'boy' или 'girl'"])
        }
        
        // СНАЧАЛА пробуем получить пользователя по device_id
        print("   Проверяем пользователя по device_id...")
        if let existingUser = try await fetchAppUserByDeviceId(deviceId: deviceId) {
            // Если роль изменилась — обновляем её в БД
            if existingUser.role != role {
                print("   🔄 Роль изменилась (\(existingUser.role ?? "nil") → \(role)), обновляем...")
                if let updated = try await updateAppUserRole(userId: existingUser.id, role: role) {
                    print("   ✅ Роль обновлена: \(updated.role ?? "nil")")
                    return updated
                }
            }
            print("   ✅ Пользователь уже существует (device_id найден), role=\(existingUser.role ?? "nil")")
            return existingUser
        }
        
        // Если пользователя нет по device_id - создаем новую запись
        print("   Пользователь не найден, создаем новую запись...")
        let bodyJson = """
        [
          {
            "id": "\(userId)",
            "device_id": "\(deviceId)",
            "role": "\(role)"
          }
        ]
        """
        print("📤 upsertAppUser body: \(bodyJson)")
        
        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15
        
        print("📡 upsertAppUser: POST /app_users")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            print("❌ upsertAppUser: нет HTTPResponse")
            throw NSError(domain: "PairService", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Нет ответа от сервера"])
        }
        
        let responseBody = String(data: data, encoding: .utf8) ?? ""
        print("📥 upsertAppUser: HTTP \(http.statusCode)")
        print("📥 Response: \(responseBody)")
        
        guard (200..<300).contains(http.statusCode) else {
            print("❌ upsertAppUser HTTP \(http.statusCode)")
            
            if responseBody.contains("23505") {
                print("❌ UNIQUE constraint: device_id уже существует в БД")
                throw NSError(domain: "PairService", code: 23505,
                              userInfo: [NSLocalizedDescriptionKey: "Этот deviceId уже зарегистрирован в системе"])
            } else if responseBody.contains("23514") {
                throw NSError(domain: "PairService", code: 23514,
                              userInfo: [NSLocalizedDescriptionKey: "Роль должна быть 'boy' или 'girl' (CHECK constraint)"])
            }
            
            throw NSError(domain: "PairService", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка создания пользователя: \(responseBody)"])
        }
        
        do {
            let users = try jsonDecoder.decode([AppUserDTO].self, from: data)
            guard let user = users.first else {
                print("❌ upsertAppUser: пустой массив в ответе")
                throw NSError(domain: "PairService", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "Пустой ответ от БД"])
            }
            
            print("✅ upsertAppUser: success, user.id=\(user.id), role=\(user.role ?? "nil")")
            return user
        } catch let decodingError as DecodingError {
            print("❌ DECODING ERROR in upsertAppUser:")
            print("   Error: \(decodingError)")
            print("   Response: \(responseBody)")
            throw NSError(domain: "PairService", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка декодирования: \(decodingError)"])
        }
    }
    
    /// Обновить роль пользователя по userId
    private func updateAppUserRole(userId: String, role: String) async throws -> AppUserDTO? {
        var comps = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [URLQueryItem(name: "id", value: "eq.\(userId)")]
        var request = URLRequest(url: comps.url!)
        request.httpMethod = "PATCH"
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["role": role])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 10
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        let users = try? jsonDecoder.decode([AppUserDTO].self, from: data)
        return users?.first
    }

    /// Получить пользователя по device_id
    private func fetchAppUserByDeviceId(deviceId: String) async throws -> AppUserDTO? {
        print("🔗 PairService.fetchAppUserByDeviceId: deviceId=\(deviceId)")
        
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "device_id", value: "eq.\(deviceId)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        
        print("📡 fetchAppUserByDeviceId: GET /app_users?device_id=eq.\(deviceId)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let errBody = String(data: data, encoding: .utf8) ?? ""
            print("❌ fetchAppUserByDeviceId HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0): \(errBody)")
            return nil
        }
        
        print("📥 fetchAppUserByDeviceId: HTTP 200")
        
        do {
            let users = try jsonDecoder.decode([AppUserDTO].self, from: data)
            if let user = users.first {
                print("✅ fetchAppUserByDeviceId: найден user.id=\(user.id), role=\(user.role ?? "nil")")
                return user
            } else {
                print("ℹ️ fetchAppUserByDeviceId: пользователь не найден")
                return nil
            }
        } catch let decodingError as DecodingError {
            print("❌ DECODING ERROR in fetchAppUserByDeviceId:")
            print("   Error: \(decodingError)")
            return nil
        }
    }
    
    /// Получить пользователя по userId
    func fetchAppUserById(userId: String) async throws -> AppUserDTO? {
        print("🔗 PairService.fetchAppUserById: userId=\(userId)")
        
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "id", value: "eq.\(userId)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        
        print("📡 fetchAppUserById: GET /app_users?id=eq.\(userId)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            print("❌ fetchAppUserById HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
            return nil
        }
        
        let _ = String(data: data, encoding: .utf8) ?? ""
        print("📥 fetchAppUserById: HTTP 200")
        
        do {
            let users = try jsonDecoder.decode([AppUserDTO].self, from: data)
            if let user = users.first {
                print("✅ fetchAppUserById: найден user.id=\(user.id), role=\(user.role ?? "nil")")
                return user
            } else {
                print("ℹ️ fetchAppUserById: пользователь не найден")
                return nil
            }
        } catch {
            print("❌ fetchAppUserById decoding error: \(error)")
            return nil
        }
    }
    
    // MARK: - pairs (CREATE)
    
    /// Создать новую пару
    /// - owner_user_id FK -> app_users(id), имеет UNIQUE index
    /// - owner_device_id text UNIQUE
    /// - Отправляем ТОЛЬКО эти два поля!
    /// - invite_code генерируется триггером trg_pairs_invite
    /// - return=representation чтобы получить обратно с кодом
    func createPair(ownerUserId: String, ownerDeviceId: String, ownerRole: String) async throws -> PairDTO {
        print("🔗 PairService.createPair: ownerUserId=\(ownerUserId), ownerDeviceId=\(ownerDeviceId), ownerRole=\(ownerRole)")
        
        let bodyJson = """
        [
          {
            "owner_user_id": "\(ownerUserId)",
            "owner_device_id": "\(ownerDeviceId)"
          }
        ]
        """
        print("📤 createPair body: \(bodyJson)")
        
        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15
        
        print("📡 createPair: POST /pairs")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            print("❌ createPair: нет HTTPResponse")
            throw NSError(domain: "PairService", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Нет ответа от сервера"])
        }
        
        print("📥 createPair: HTTP \(http.statusCode)")
        
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("❌ createPair HTTP \(http.statusCode): \(body)")
            
            if body.contains("23503") {
                throw NSError(domain: "PairService", code: 23503,
                              userInfo: [NSLocalizedDescriptionKey: "FK ошибка: owner_user_id не существует в app_users"])
            } else if body.contains("23505") {
                throw NSError(domain: "PairService", code: 23505,
                              userInfo: [NSLocalizedDescriptionKey: "owner_user_id уже в паре (uq_pairs_owner_user UNIQUE индекс)"])
            }
            
            throw NSError(domain: "PairService", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка создания пары: \(body)"])
        }
        
        let pairs = try jsonDecoder.decode([PairDTO].self, from: data)
        guard let pair = pairs.first else {
            print("❌ createPair: пустой ответ")
            throw NSError(domain: "PairService", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Пустой ответ от БД"])
        }
        
        print("✅ createPair: pair.id=\(pair.id), code=\(pair.inviteCode ?? "nil")")
        return pair
    }
    
    // MARK: - pair_members (INSERT)
    
    /// Добавить пользователя в пару (pair_members)
    /// - pair_id FK -> pairs(id) ON DELETE CASCADE
    /// - user_id FK -> app_users(id) ON DELETE CASCADE
    /// - PK (pair_id, user_id)
    /// - UNIQUE индекс на user_id: один user только в одной паре!
    func addPairMember(pairId: String, userId: String) async throws {
        print("🔗 PairService.addPairMember: pairId=\(pairId), userId=\(userId)")
        
        let bodyJson = """
        [
          {
            "pair_id": "\(pairId)",
            "user_id": "\(userId)"
          }
        ]
        """
        print("📤 addPairMember body: \(bodyJson)")
        
        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_members"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15
        
        print("📡 addPairMember: POST /pair_members")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            print("❌ addPairMember: нет HTTPResponse")
            throw NSError(domain: "PairService", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Нет ответа от сервера"])
        }
        
        print("📥 addPairMember: HTTP \(http.statusCode)")
        
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("❌ addPairMember HTTP \(http.statusCode): \(body)")
            
            if body.contains("23505") {
                throw NSError(domain: "PairService", code: 23505,
                              userInfo: [NSLocalizedDescriptionKey: "Пользователь уже в другой паре (uniq_user_one_pair UNIQUE индекс)"])
            } else if body.contains("23503") {
                throw NSError(domain: "PairService", code: 23503,
                              userInfo: [NSLocalizedDescriptionKey: "pair_id или user_id не существует (FK нарушение)"])
            }
            
            throw NSError(domain: "PairService", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка добавления member: \(body)"])
        }
        
        print("✅ addPairMember: успешно добавлен")
    }
    
    // MARK: - pairs (READ)
    
    /// Получить пару по ID
    func fetchPairById(pairId: String) async throws -> PairDTO? {
        print("🔗 PairService.fetchPairById: pairId=\(pairId)")
        
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "id", value: "eq.\(pairId)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        
        print("📡 fetchPairById: GET /pairs?id=eq.\(pairId)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("❌ fetchPairById HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0): \(body)")
            return nil
        }
        
        let pairs = try jsonDecoder.decode([PairDTO].self, from: data)
        if let pair = pairs.first {
            print("✅ fetchPairById: pair.id=\(pair.id), activated=\(pair.activatedAt != nil)")
        }
        return pairs.first
    }
    
    /// Получить пару по invite_code
    func fetchPairByInviteCode(inviteCode: String) async throws -> PairDTO? {
        print("🔗 PairService.fetchPairByInviteCode: code=\(inviteCode)")
        
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "invite_code", value: "eq.\(inviteCode)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        
        print("📡 fetchPairByInviteCode: GET /pairs?invite_code=eq.\(inviteCode)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("❌ fetchPairByInviteCode HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0): \(body)")
            return nil
        }
        
        let pairs = try jsonDecoder.decode([PairDTO].self, from: data)
        if let pair = pairs.first {
            print("✅ fetchPairByInviteCode: pair.id=\(pair.id)")
        } else {
            print("⚠️ fetchPairByInviteCode: код не найден")
        }
        return pairs.first
    }
    
    /// Получить пару по owner_user_id
    func fetchPairByOwnerUserId(ownerUserId: String) async throws -> PairDTO? {
        print("🔗 PairService.fetchPairByOwnerUserId: userId=\(ownerUserId)")
        
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "owner_user_id", value: "eq.\(ownerUserId)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        
        print("📡 fetchPairByOwnerUserId: GET /pairs?owner_user_id=eq.\(ownerUserId)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("❌ fetchPairByOwnerUserId HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0): \(body)")
            return nil
        }
        
        let pairs = try jsonDecoder.decode([PairDTO].self, from: data)
        if let pair = pairs.first {
            print("✅ fetchPairByOwnerUserId: pair.id=\(pair.id)")
        } else {
            print("ℹ️ fetchPairByOwnerUserId: пара не найдена")
        }
        return pairs.first
    }

    /// Ищет пару где device_id = owner_device_id ИЛИ partner_device_id
    func fetchPairByDeviceId(deviceId: String) async throws -> PairDTO? {
        print("🔍 PairService.fetchPairByDeviceId: deviceId=\(deviceId)")
        for field in ["owner_device_id", "partner_device_id"] {
            var comps = URLComponents(
                url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
                resolvingAgainstBaseURL: false
            )!
            comps.queryItems = [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: field, value: "eq.\(deviceId)"),
                URLQueryItem(name: "limit", value: "1")
            ]
            var req = URLRequest(url: comps.url!)
            req.httpMethod = "GET"
            req.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
            req.timeoutInterval = 10
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let body = String(data: data, encoding: .utf8) ?? ""
            print("📥 fetchPairByDeviceId (\(field)): HTTP \(status), body=\(body.prefix(100))")
            if status == 200,
               let pairs = try? jsonDecoder.decode([PairDTO].self, from: data),
               let pair = pairs.first {
                print("✅ fetchPairByDeviceId: найдена пара id=\(pair.id) через \(field)")
                return pair
            }
        }
        return nil
    }

    // MARK: - pairs (UPDATE for partner)

    /// Добавить партнёра в пару (UPDATE partner_user_id и partner_device_id)
    /// - partner_user_id FK -> app_users(id), имеет UNIQUE index
    /// - partner_device_id text UNIQUE
    /// - PATCH /pairs?id=eq.pairId с обоими полями
    /// - Триггер trg_pairs_activated_at АВТОМАТИЧЕСКИ установит activated_at=now()!
    func joinPair(pairId: String, partnerUserId: String, partnerDeviceId: String, partnerRole: String) async throws -> PairDTO {
        print("🔗 PairService.joinPair: pairId=\(pairId), partnerUserId=\(partnerUserId), partnerRole=\(partnerRole)")
        
        let bodyJson = """
        {
          "partner_user_id": "\(partnerUserId)",
          "partner_device_id": "\(partnerDeviceId)"
        }
        """
        print("📤 joinPair body: \(bodyJson)")
        
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(pairId)")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "PATCH"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15
        
        print("📡 joinPair: PATCH /pairs?id=eq.\(pairId)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            print("❌ joinPair: нет HTTPResponse")
            throw NSError(domain: "PairService", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Нет ответа от сервера"])
        }
        
        print("📥 joinPair: HTTP \(http.statusCode)")
        
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("❌ joinPair HTTP \(http.statusCode): \(body)")
            
            // Ошибка 42703: триггер пытается обновить поле которого нет (updated_at)
            if body.contains("42703") && body.contains("updated_at") {
                print("⚠️ joinPair: ошибка триггера updated_at")
                print("⚠️ Попыткаемся повторить запрос БЕЗ триггера обновления...")
                
                // Пробуем еще раз - может быть триггер просто не работает
                // но данные все равно обновятся
                throw NSError(domain: "PairService", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "Ошибка триггера БД: поле updated_at не найдено. Пожалуйста, добавьте это поле в таблицу pairs или удалите триггер set_updated_at()"])
            } else if body.contains("23505") {
                throw NSError(domain: "PairService", code: 23505,
                              userInfo: [NSLocalizedDescriptionKey: "partner_user_id или partner_device_id уже в другой паре (UNIQUE индекс нарушен)"])
            }
            
            throw NSError(domain: "PairService", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка присоединения к паре: \(body)"])
        }
        
        let pairs = try jsonDecoder.decode([PairDTO].self, from: data)
        guard let pair = pairs.first else {
            print("❌ joinPair: пустой ответ")
            throw NSError(domain: "PairService", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Пустой ответ от БД"])
        }
        
        print("✅ joinPair: успешно, activated=\(pair.activatedAt != nil)")
        return pair
    }
    
    // MARK: - Delete Pair
    
    /// Удалить пару и связанные данные
    func deletePair(pairId: String) async throws {
        print("🔗 PairService.deletePair: pairId=\(pairId)")
        
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(pairId)")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "DELETE"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        
        print("📡 deletePair: DELETE /pairs?id=eq.\(pairId)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            print("❌ deletePair: нет HTTPResponse")
            throw NSError(domain: "PairService", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Нет ответа от сервера"])
        }
        
        let responseBody = String(data: data, encoding: .utf8) ?? ""
        print("📥 deletePair: HTTP \(http.statusCode)")
        
        guard (200..<300).contains(http.statusCode) else {
            print("❌ deletePair HTTP \(http.statusCode): \(responseBody)")
            throw NSError(domain: "PairService", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка удаления пары: \(responseBody)"])
        }
        
        print("✅ deletePair: успешно удалена пара")
    }
}
