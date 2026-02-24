import Foundation

// MARK: - DTO

public struct UserProfileDTO: Identifiable, Codable {
    public var id: String { userId }
    public var userId: String
    public var pairId: String?
    public var displayName: String?
    public var birthDate: String?   // "yyyy-MM-dd"
    public var about: String?
    public var avatarUrl: String?
    public var createdAt: Date?
    public var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case userId     = "user_id"
        case pairId     = "pair_id"
        case displayName = "display_name"
        case birthDate  = "birth_date"
        case about
        case avatarUrl  = "avatar_url"
        case createdAt  = "created_at"
        case updatedAt  = "updated_at"
    }
}

// relationship_start_date добавляем в PairDTO через extension
extension PairDTO {
    // Декодируется отдельно через PairWithDateDTO
}

public struct PairWithDateDTO: Identifiable, Codable {
    public let id: String
    public let inviteCode: String?
    public let ownerUserId: String?
    public let ownerDeviceId: String?
    public let partnerUserId: String?
    public let partnerDeviceId: String?
    public let activatedAt: Date?
    public let createdAt: Date?
    public let relationshipStartDate: String?  // "yyyy-MM-dd"

    enum CodingKeys: String, CodingKey {
        case id
        case inviteCode           = "invite_code"
        case ownerUserId          = "owner_user_id"
        case ownerDeviceId        = "owner_device_id"
        case partnerUserId        = "partner_user_id"
        case partnerDeviceId      = "partner_device_id"
        case activatedAt          = "activated_at"
        case createdAt            = "created_at"
        case relationshipStartDate = "relationship_start_date"
    }
}

// MARK: - ProfileService

class ProfileService {
    static let shared = ProfileService()
    private init() {}

    private let SUPABASE_URL = URL(string: "https://koyqeszgpnczmluqbueo.supabase.co")!
    private let SUPABASE_ANON_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImtveXFlc3pncG5jem1sdXFidWVvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjQ2NTU0NTEsImV4cCI6MjA4MDIzMTQ1MX0.J8TCpcbbvET9xifPEHaLlE-fazQiK5XQokXS_niPb7c"

    private var accessToken: String? {
        UserDefaults.standard.string(forKey: "supabase_access_token")
    }

    private func makeRequest(url: URL, method: String, body: Data? = nil) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        let token = accessToken ?? SUPABASE_ANON_KEY
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = body
        req.timeoutInterval = 15
        return req
    }

    private func jsonDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    // MARK: - fetchMyProfile

    func fetchMyProfile(userId: String) async throws -> UserProfileDTO? {
        print("🧑 ProfileService.fetchMyProfile: userId=\(userId)")
        var comps = URLComponents(url: SUPABASE_URL.appendingPathComponent("rest/v1/user_profiles"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(userId)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        let req = makeRequest(url: comps.url!, method: "GET")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let body = String(data: data, encoding: .utf8) ?? ""
        guard let http = resp as? HTTPURLResponse else { throw ProfileError.badResponse }
        print("📥 fetchMyProfile: HTTP \(http.statusCode), body=\(body)")
        guard (200..<300).contains(http.statusCode) else { throw ProfileError.httpError(http.statusCode, body) }
        let arr = try jsonDecoder().decode([UserProfileDTO].self, from: data)
        return arr.first
    }

    // MARK: - upsertMyProfile

    func upsertMyProfile(_ profile: UserProfileDTO) async throws -> UserProfileDTO {
        print("💾 ProfileService.upsertMyProfile: userId=\(profile.userId)")
        let url = SUPABASE_URL.appendingPathComponent("rest/v1/user_profiles")
        var dict: [String: Any] = [
            "user_id": profile.userId
        ]
        if let pairId = profile.pairId { dict["pair_id"] = pairId }
        if let name = profile.displayName { dict["display_name"] = name }
        if let bd = profile.birthDate { dict["birth_date"] = bd }
        if let about = profile.about { dict["about"] = about }
        if let avatar = profile.avatarUrl { dict["avatar_url"] = avatar }

        let bodyData = try JSONSerialization.data(withJSONObject: [dict])
        var req = makeRequest(url: url, method: "POST", body: bodyData)
        req.setValue("return=representation, resolution=merge-duplicates", forHTTPHeaderField: "Prefer")

        let (data, resp) = try await URLSession.shared.data(for: req)
        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        guard let http = resp as? HTTPURLResponse else { throw ProfileError.badResponse }
        print("📥 upsertMyProfile: HTTP \(http.statusCode), body=\(bodyStr)")

        if http.statusCode == 409 {
            // Fallback: PATCH
            return try await patchMyProfile(profile)
        }
        guard (200..<300).contains(http.statusCode) else { throw ProfileError.httpError(http.statusCode, bodyStr) }
        let arr = try jsonDecoder().decode([UserProfileDTO].self, from: data)
        guard let result = arr.first else { throw ProfileError.emptyResponse }
        print("✅ upsertMyProfile: OK, userId=\(result.userId)")
        return result
    }

    private func patchMyProfile(_ profile: UserProfileDTO) async throws -> UserProfileDTO {
        var comps = URLComponents(url: SUPABASE_URL.appendingPathComponent("rest/v1/user_profiles"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "user_id", value: "eq.\(profile.userId)")]
        var dict: [String: Any] = [:]
        if let name = profile.displayName { dict["display_name"] = name }
        if let bd = profile.birthDate { dict["birth_date"] = bd }
        if let about = profile.about { dict["about"] = about }
        if let avatar = profile.avatarUrl { dict["avatar_url"] = avatar }

        let bodyData = try JSONSerialization.data(withJSONObject: dict)
        var req = makeRequest(url: comps.url!, method: "PATCH", body: bodyData)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")

        let (data, resp) = try await URLSession.shared.data(for: req)
        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        guard let http = resp as? HTTPURLResponse else { throw ProfileError.badResponse }
        print("📥 patchMyProfile: HTTP \(http.statusCode)")
        guard (200..<300).contains(http.statusCode) else { throw ProfileError.httpError(http.statusCode, bodyStr) }

        if data.isEmpty || bodyStr == "[]" {
            return try await fetchMyProfile(userId: profile.userId) ?? profile
        }
        let arr = try jsonDecoder().decode([UserProfileDTO].self, from: data)
        return arr.first ?? profile
    }

    // MARK: - fetchProfile (by userId)

    func fetchProfile(userId: String) async throws -> UserProfileDTO? {
        print("🧑 ProfileService.fetchProfile: userId=\(userId)")
        var comps = URLComponents(url: SUPABASE_URL.appendingPathComponent("rest/v1/user_profiles"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(userId)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        let req = makeRequest(url: comps.url!, method: "GET")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        guard let http = resp as? HTTPURLResponse else { throw ProfileError.badResponse }
        print("📥 fetchProfile: HTTP \(http.statusCode)")
        guard (200..<300).contains(http.statusCode) else { throw ProfileError.httpError(http.statusCode, bodyStr) }
        let arr = try jsonDecoder().decode([UserProfileDTO].self, from: data)
        return arr.first
    }

    // MARK: - fetchPartnerUserId

    func fetchPartnerUserId(pairId: String, myUserId: String) async throws -> String? {
        print("🔍 ProfileService.fetchPartnerUserId: pairId=\(pairId), myUserId=\(myUserId)")
        var comps = URLComponents(url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_members"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "pair_id", value: "eq.\(pairId)"),
            URLQueryItem(name: "user_id", value: "neq.\(myUserId)"),
            URLQueryItem(name: "select", value: "user_id"),
            URLQueryItem(name: "limit", value: "1")
        ]
        let req = makeRequest(url: comps.url!, method: "GET")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        guard let http = resp as? HTTPURLResponse else { throw ProfileError.badResponse }
        print("📥 fetchPartnerUserId: HTTP \(http.statusCode), body=\(bodyStr)")
        guard (200..<300).contains(http.statusCode) else { throw ProfileError.httpError(http.statusCode, bodyStr) }

        struct Row: Codable { let user_id: String }
        let arr = try JSONDecoder().decode([Row].self, from: data)
        return arr.first?.user_id
    }

    // MARK: - fetchPairWithDate

    func fetchPairWithDate(pairId: String) async throws -> PairWithDateDTO? {
        print("📅 ProfileService.fetchPairWithDate: pairId=\(pairId)")
        var comps = URLComponents(url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(pairId)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        let req = makeRequest(url: comps.url!, method: "GET")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        guard let http = resp as? HTTPURLResponse else { throw ProfileError.badResponse }
        print("📥 fetchPairWithDate: HTTP \(http.statusCode)")
        guard (200..<300).contains(http.statusCode) else { throw ProfileError.httpError(http.statusCode, bodyStr) }
        let arr = try jsonDecoder().decode([PairWithDateDTO].self, from: data)
        return arr.first
    }

    // MARK: - updateRelationshipStartDate

    func updateRelationshipStartDate(pairId: String, date: Date) async throws {
        print("📅 ProfileService.updateRelationshipStartDate: pairId=\(pairId)")
        var comps = URLComponents(url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "id", value: "eq.\(pairId)")]

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        let dateStr = df.string(from: date)

        let dict: [String: Any] = ["relationship_start_date": dateStr]
        let bodyData = try JSONSerialization.data(withJSONObject: dict)
        var req = makeRequest(url: comps.url!, method: "PATCH", body: bodyData)
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")

        let (data, resp) = try await URLSession.shared.data(for: req)
        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        guard let http = resp as? HTTPURLResponse else { throw ProfileError.badResponse }
        print("📥 updateRelationshipStartDate: HTTP \(http.statusCode), body=\(bodyStr)")
        guard (200..<300).contains(http.statusCode) else { throw ProfileError.httpError(http.statusCode, bodyStr) }
        print("✅ updateRelationshipStartDate: OK, date=\(dateStr)")
    }
}

// MARK: - Errors

enum ProfileError: LocalizedError {
    case badResponse
    case emptyResponse
    case httpError(Int, String)

    var errorDescription: String? {
        switch self {
        case .badResponse: return "Неверный ответ сервера"
        case .emptyResponse: return "Пустой ответ"
        case .httpError(let code, let body): return "HTTP \(code): \(body)"
        }
    }
}
