//
//  SupabaseClient.swift
//  App for me
//
//  Created by Alex on 03.12.2025.
//

import Foundation
import Supabase

// ❗ СЮДА ВСТАВЬ СВОИ URL И КЛЮЧ ИЗ SUPABASE
private let SUPABASE_URL = URL(string: "https://koyqeszgpnczmluqbueo.supabase.co")!
private let SUPABASE_ANON_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImtveXFlc3pncG5jem1sdXFidWVvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjQ2NTU0NTEsImV4cCI6MjA4MDIzMTQ1MX0.J8TCpcbbvET9xifPEHaLlE-fazQiK5XQokXS_niPb7c"  // anon public key

// Storage (bucket для достижений)
// Имя должно совпадать с тем, что в Supabase Storage. По присланному URL — "achievement_photo".
private let ACHIEVEMENT_BUCKET = "achievement_photo"

// Настройка JSON-декодера
private let supabaseJSONDecoder: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    decoder.dateDecodingStrategy = .iso8601
    return decoder
}()

// MARK: - Модель события

struct Event: Identifiable, Decodable {
    let id: String
    let deviceId: String
    let eventType: String
    let payload: [String: String?]?
    let createdAt: String
}

// MARK: - Магазин (store_items)

struct StoreItemDTO: Identifiable, Codable {
    let id: String
    var deviceId: String?
    var title: String
    var description: String?
    var priceHearts: Int
    var emoji: String
    var maxQuantity: Int?
    var enabled: Bool
}

// MARK: - Лимитированные товары (limited_store_items)

struct LimitedStoreItemDTO: Identifiable, Decodable {
    let id: String
    var deviceId: String?
    var title: String
    var description: String?
    var priceHearts: Int
    var emoji: String
    var maxQuantity: Int?
    var enabled: Bool
    var startsAt: Date?
    var endsAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case deviceId = "device_id"
        case title
        case description
        case priceHearts = "price_hearts"
        case emoji
        case maxQuantity = "max_quantity"
        case enabled
        case startsAt = "starts_at"
        case endsAt = "ends_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        id = try c.decode(String.self, forKey: .id)
        deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description)
        priceHearts = try c.decodeIfPresent(Int.self, forKey: .priceHearts) ?? 0
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? "❤️"
        maxQuantity = try c.decodeIfPresent(Int.self, forKey: .maxQuantity)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true

        func parseDate(_ s: String) -> Date? {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = iso.date(from: s) { return d }

            let f1 = DateFormatter()
            f1.locale = Locale(identifier: "en_US_POSIX")
            f1.timeZone = TimeZone(secondsFromGMT: 0)
            f1.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSZ"
            if let d = f1.date(from: s) { return d }

            let f2 = DateFormatter()
            f2.locale = Locale(identifier: "en_US_POSIX")
            f2.timeZone = TimeZone(secondsFromGMT: 0)
            f2.dateFormat = "yyyy-MM-dd HH:mm:ssZ"
            if let d = f2.date(from: s) { return d }

            return nil
        }

        if let rawStart = try c.decodeIfPresent(String.self, forKey: .startsAt) {
            startsAt = parseDate(rawStart)
        } else {
            startsAt = nil
        }

        if let rawEnd = try c.decodeIfPresent(String.self, forKey: .endsAt) {
            endsAt = parseDate(rawEnd)
        } else {
            endsAt = nil
        }
    }

    init(
        id: String,
        deviceId: String?,
        title: String,
        description: String?,
        priceHearts: Int,
        emoji: String,
        maxQuantity: Int?,
        enabled: Bool,
        startsAt: Date?,
        endsAt: Date?
    ) {
        self.id = id
        self.deviceId = deviceId
        self.title = title
        self.description = description
        self.priceHearts = priceHearts
        self.emoji = emoji
        self.maxQuantity = maxQuantity
        self.enabled = enabled
        self.startsAt = startsAt
        self.endsAt = endsAt
    }
}

// MARK: - Комплименты (compliments)

struct ComplimentDTO: Identifiable, Codable {
    let id: String
    var deviceId: String?
    var text: String
    var enabled: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case deviceId = "device_id"
        case text
        case enabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        id = try c.decode(String.self, forKey: .id)
        deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }

    init(id: String, deviceId: String?, text: String, enabled: Bool) {
        self.id = id
        self.deviceId = deviceId
        self.text = text
        self.enabled = enabled
    }
}

// MARK: - Tasks (tasks)

enum TaskStatus: String, Codable, CaseIterable {
    case notAccepted = "not_accepted"
    case inProgress  = "in_progress"
    case inReview    = "in_review"
    case done        = "completed"
}

enum TaskDifficulty: String, Codable, CaseIterable {
    case easy = "easy"
    case normal = "normal"
    case hard = "hard"
}

enum TaskRepeatRule: String, Codable, CaseIterable {
    case none      = "none"
    case every3sec = "sec3"
    case hourly    = "hour1"
    case every12h  = "hour12"
    case daily     = "hour24"
    case every3d   = "day3"
    case weekly    = "day7"
    case every14d  = "day14"
    case monthly   = "month1"
}

struct TaskDTO: Identifiable, Codable {
    let id: String
    var deviceId: String?
    var title: String
    var description: String?
    var enabled: Bool

    var status: TaskStatus
    var difficulty: TaskDifficulty
    var repeatRule: TaskRepeatRule

    var startsAt: Date?
    var endsAt: Date?
    var dueAt: Date?
    var nextAvailableAt: Date?

    var rewardHearts: Int = 0

    enum CodingKeys: String, CodingKey {
        case id
        case deviceId       = "device_id"
        case title
        case description
        case enabled
        case status
        case difficulty
        case repeatRule     = "repeat_rule"
        case startsAt       = "starts_at"
        case endsAt         = "ends_at"
        case dueAt          = "due_at"
        case nextAvailableAt = "next_available_at"
        case rewardHearts   = "reward_hearts"
    }

    // MARK: - Вычисляемые свойства доступности

    /// Задание истекло (ends_at или due_at в прошлом)
    var isExpired: Bool {
        let now = Date()
        if let end = endsAt, end < now { return true }
        if let due = dueAt, due < now { return true }
        return false
    }

    /// Задание ещё не началось (starts_at или next_available_at в будущем)
    var isNotYetAvailable: Bool {
        let now = Date()
        if let start = startsAt, start > now { return true }
        if let next = nextAvailableAt, next > now { return true }
        return false
    }

    /// Дата когда задание станет доступно
    var availableAt: Date? {
        let candidates = [startsAt, nextAvailableAt].compactMap { $0 }
        return candidates.filter { $0 > Date() }.min()
    }

    /// Дата истечения задания
    var expiresAt: Date? {
        [endsAt, dueAt].compactMap { $0 }.min()
    }
}

extension Event {
    var friendlyIcon: String {
        switch eventType {
        case "daily_claim": return "🎁"
        case "purchase": return "🛍"
        case "remote_adjust": return "💌"
        case "task_reward": return "🏆"
        case "debug_app_start": return "🧪"
        default: return "📌"
        }
    }

    var friendlyTitle: String {
        switch eventType {
        case "daily_claim": return "Ежедневный бонус"
        case "purchase": return "Покупка награды"
        case "remote_adjust": return "Изменение сердечек"
        case "task_reward": return "Награда за задание"
        case "debug_app_start": return "Запуск приложения"
        default:
            return "Активность в приложении"
        }
    }

    var friendlyDescription: String? {
        switch eventType {
        case "daily_claim":
            let balance = payloadValue("new_balance")
            let streak = payloadValue("streak")
            var parts: [String] = []
            if let balance = balance { parts.append("Баланс: \(balance) ❤️") }
            if let streak = streak { parts.append("Серия: \(streak) дней подряд") }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")

        case "purchase":
            let title = payloadValue("item_title") ?? payloadValue("item_id")
            let price = payloadValue("price_hearts")
            let balance = payloadValue("new_balance")
            var text = title != nil ? "Куплена награда «\(title!)»" : "Покупка награды"
            var details: [String] = []
            if let price = price { details.append("−\(price) ❤️") }
            if let balance = balance { details.append("баланс: \(balance) ❤️") }
            if !details.isEmpty { text += " (\(details.joined(separator: ", ")))" }
            return text

        case "task_reward":
            let title = payloadValue("task_title")
            let delta = payloadValue("delta")
            var text = "Награда за задание"
            if let title = title, !title.isEmpty { text += " «\(title)»" }
            if let delta = delta { text += ": +\(delta) ❤️" }
            return text

        default:
            return nil
        }
    }
    
    var notificationBody: String {
        switch eventType {
        case "daily_claim":
            let balance = payloadValue("new_balance")
            return balance != nil
                ? "Она забрала ежедневный бонус. Баланс: \(balance!) ❤️"
                : "Она забрала ежедневный бонус ❤️"

        case "purchase":
            let title = payloadValue("item_title") ?? payloadValue("item_id") ?? "награду"
            let price = payloadValue("price_hearts")
            if let price = price {
                return "Покупка: «\(title)» за \(price) ❤️"
            } else {
                return "Покупка: «\(title)»"
            }

        case "remote_adjust":
            let delta = payloadValue("delta").flatMap { Int($0) }
            let balance = payloadValue("new_balance")
            if let delta = delta {
                if delta > 0 {
                    return "Ты подарил ей +\(delta) ❤️. Баланс: \(balance ?? "?")"
                } else {
                    return "Ты забрал \(-delta) ❤️. Баланс: \(balance ?? "?")"
                }
            } else {
                return friendlyDescription ?? friendlyTitle
            }

        case "task_reward":
            let title = payloadValue("task_title") ?? "задание"
            let delta = payloadValue("delta") ?? "0"
            return "Награда: «\(title)» +\(delta) ❤️"

        default:
            return friendlyDescription ?? friendlyTitle
        }
    }
    
    var formattedCreatedAt: String {
        if let d = parseSupabaseTimestamp(createdAt) {
            return formatLocalDateTime(d)
        }
        if createdAt.count >= 16 {
            return createdAt
                .prefix(16)
                .replacingOccurrences(of: "T", with: " ")
        }
        return createdAt
    }
    
    var lastKnownBalance: Int? {
        guard let dict = payload else { return nil }
        if let rawOpt = dict["new_balance"], let raw = rawOpt, let value = Int(raw) {
            return value
        }
        return nil
    }
    
    var lastKnownStreak: Int? {
        guard let dict = payload else { return nil }
        if let rawOpt = dict["streak"], let raw = rawOpt, let value = Int(raw) {
            return value
        }
        return nil
    }
    
    private func payloadValue(_ key: String) -> String? {
        guard let dict = payload else { return nil }
        if let v = dict[key] { return v }
        return nil
    }
}

// MARK: - Helper Functions (должны быть ДО использования в PairMailDTO)

private func jsonEscape(_ s: String) -> String {
    s.replacingOccurrences(of: "\"", with: "\\\"")
}

private func iso8601String(_ date: Date) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: date)
}

private func parseSupabaseTimestamp(_ raw: String) -> Date? {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return nil }

    let iso1 = ISO8601DateFormatter()
    iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = iso1.date(from: s) { return d }

    let iso2 = ISO8601DateFormatter()
    iso2.formatOptions = [.withInternetDateTime]
    if let d = iso2.date(from: s) { return d }

    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)

    let formats = [
        "yyyy-MM-dd HH:mm:ss.SSSXXXXX",
        "yyyy-MM-dd HH:mm:ssXXXXX",
        "yyyy-MM-dd HH:mm:ss.SSSX",
        "yyyy-MM-dd HH:mm:ssX",
        "yyyy-MM-dd HH:mm:ss.SSSZ",
        "yyyy-MM-dd HH:mm:ssZ"
    ]

    for fmt in formats {
        f.dateFormat = fmt
        if let d = f.date(from: s) { return d }
    }

    return nil
}

private func formatLocalDateTime(_ date: Date) -> String {
    let df = DateFormatter()
    df.locale = Locale.current
    df.timeZone = TimeZone.current
    df.dateFormat = "dd.MM.yyyy HH:mm"
    return df.string(from: date)
}

// Простая мапа Content-Type по расширению файла
private func mimeType(forFileName name: String) -> String {
    let lower = name.lowercased()
    if lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") { return "image/jpeg" }
    if lower.hasSuffix(".png") { return "image/png" }
    if lower.hasSuffix(".heic") { return "image/heic" }
    if lower.hasSuffix(".gif") { return "image/gif" }
    return "application/octet-stream"
}

// MARK: - Пара Mail (pair_mail)

struct PairMailDTO: Identifiable, Codable {
    let id: String
    var pairId: String
    var senderUserId: String
    var receiverUserId: String
    var subject: String?
    var body: String
    var createdAt: Date?
    var readAt: Date?
    var deletedBySender: Bool
    var deletedByReceiver: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case pairId = "pair_id"
        case senderUserId = "sender_user_id"
        case receiverUserId = "receiver_user_id"
        case subject
        case body
        case createdAt = "created_at"
        case readAt = "read_at"
        case deletedBySender = "deleted_by_sender"
        case deletedByReceiver = "deleted_by_receiver"
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        pairId = try container.decode(String.self, forKey: .pairId)
        senderUserId = try container.decode(String.self, forKey: .senderUserId)
        receiverUserId = try container.decode(String.self, forKey: .receiverUserId)
        subject = try container.decodeIfPresent(String.self, forKey: .subject)
        body = try container.decode(String.self, forKey: .body)
        deletedBySender = try container.decode(Bool.self, forKey: .deletedBySender)
        deletedByReceiver = try container.decode(Bool.self, forKey: .deletedByReceiver)
        
        if let createdAtStr = try container.decodeIfPresent(String.self, forKey: .createdAt) {
            createdAt = parseSupabaseTimestamp(createdAtStr)
        } else {
            createdAt = nil
        }
        
        if let readAtStr = try container.decodeIfPresent(String.self, forKey: .readAt) {
            readAt = parseSupabaseTimestamp(readAtStr)
        } else {
            readAt = nil
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(pairId, forKey: .pairId)
        try container.encode(senderUserId, forKey: .senderUserId)
        try container.encode(receiverUserId, forKey: .receiverUserId)
        try container.encodeIfPresent(subject, forKey: .subject)
        try container.encode(body, forKey: .body)
        try container.encode(deletedBySender, forKey: .deletedBySender)
        try container.encode(deletedByReceiver, forKey: .deletedByReceiver)
        
        if let createdAt = createdAt {
            try container.encode(iso8601String(createdAt), forKey: .createdAt)
        }
        if let readAt = readAt {
            try container.encode(iso8601String(readAt), forKey: .readAt)
        }
    }
}

// MARK: - Пары (app_users, pairs, pair_members)


final class SupabaseClient {
    static let shared = SupabaseClient()
    private init() {}

    // Экземпляр официального Supabase Swift SDK (для auth и др. SDK-функций)
    let client = Supabase.SupabaseClient(
        supabaseURL: SUPABASE_URL,
        supabaseKey: SUPABASE_ANON_KEY,
        options: .init(
            auth: .init(
                emitLocalSessionAsInitialSession: true
            )
        )
    )

    // MARK: - События

    func fetchEvents(limit: Int = 50) async throws -> [Event] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/events"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "\(limit)")
        ]

        let url = components.url!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseClient", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Неизвестный ответ от сервера"])
        }

        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseClient", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Supabase error \(http.statusCode): \(body)"])
        }

        let events = try supabaseJSONDecoder.decode([Event].self, from: data)
        return events
    }

    func insertEvent(deviceId: String, eventType: String, payload: [String: String]? = nil) async throws {
        let payloadJsonString: String
        if let payload = payload, !payload.isEmpty {
            let parts = payload.map { key, value in
                "\"\(jsonEscape(key))\":\"\(jsonEscape(value))\""
            }
            payloadJsonString = "{\(parts.joined(separator: ","))}"
        } else {
            payloadJsonString = "null"
        }

        let bodyJson = """
        [
          {
            "device_id": "\(jsonEscape(deviceId))",
            "event_type": "\(jsonEscape(eventType))",
            "payload": \(payloadJsonString)
          }
        ]
        """

        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/events"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(
                domain: "SupabaseInsertEvent",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось создать событие: \(body)"]
            )
        }
    }

    /// Создать событие награды за задание и сразу положить в payload новый баланс (как daily_claim)
    func awardTaskReward(for task: TaskDTO) async throws {
        guard let deviceId = task.deviceId, !deviceId.isEmpty else { return }
        let delta = task.rewardHearts
        guard delta > 0 else { return }

        // Получаем текущий баланс, вычисляя его из всех событий текущего устройства
        var newBalanceField: String? = nil
        do {
            let allEvents = try await fetchEvents(limit: 100)
            // Фильтруем события для данного устройства
            let deviceEvents = allEvents.filter { $0.deviceId == deviceId }
            // Ищем последнее событие с известным балансом
            if let lastWithBalance = deviceEvents.first(where: { $0.lastKnownBalance != nil }) {
                let currentBalance = lastWithBalance.lastKnownBalance ?? 0
                let newBalance = currentBalance + delta
                newBalanceField = String(newBalance)
            }
        } catch {
            // Если не удалось — просто не кладём new_balance (не критично для вставки)
            print("awardTaskReward: failed to fetch and calculate balance, error:", error)
        }

        var payload: [String: String] = [
            "delta": "\(delta)",
            "task_id": task.id,
            "task_title": task.title
        ]
        if let nb = newBalanceField {
            payload["new_balance"] = nb
        }

        try await insertEvent(deviceId: deviceId, eventType: "task_reward", payload: payload)
    }

    // MARK: - Магазин (store_items)

    func fetchStoreItems(for deviceId: String?) async throws -> [StoreItemDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/store_items"),
            resolvingAgainstBaseURL: false
        )!

        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "price_hearts.asc")
        ]

        let url = components.url!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        print("⚙️ fetchStoreItems start, deviceId =", deviceId ?? "nil")
        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseStore", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"])
        }

        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        print("📦 fetchStoreItems status =", http.statusCode)
        print("📦 fetchStoreItems raw body =", bodyStr)

        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "SupabaseStore", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки товаров: \(bodyStr)"])
        }

        let allItems = try supabaseJSONDecoder.decode([StoreItemDTO].self, from: data)
        print("📊 fetchStoreItems decoded count =", allItems.count)

        if let deviceId = deviceId, !deviceId.isEmpty {
            let filtered = allItems.filter { dto in
                dto.deviceId == nil || dto.deviceId == deviceId
            }
            print("📊 fetchStoreItems filtered count =", filtered.count)
            return filtered
        } else {
            return allItems
        }
    }

    func saveStoreItem(_ item: StoreItemDTO) async throws {
        let deviceIdPart: String
        if let dev = item.deviceId, !dev.isEmpty {
            deviceIdPart = "\"\(jsonEscape(dev))\""
        } else {
            deviceIdPart = "null"
        }

        let bodyJson = """
        [
          {
            "id": "\(jsonEscape(item.id))",
            "device_id": \(deviceIdPart),
            "title": "\(jsonEscape(item.title))",
            "description": \(item.description != nil ? "\"\(jsonEscape(item.description!))\"" : "null"),
            "price_hearts": \(item.priceHearts),
            "emoji": "\(jsonEscape(item.emoji))",
            "max_quantity": \(item.maxQuantity != nil ? "\(item.maxQuantity!)" : "null"),
            "enabled": \(item.enabled ? "true" : "false")
          }
        ]
        """

        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/store_items"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal, resolution=merge-duplicates", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "SupabaseStoreSave",
                          code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось сохранить товар"])
        }
    }

    func deleteStoreItem(id: String) async throws {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/store_items"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id)")
        ]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "DELETE"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseStoreDelete",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось удалить товар"]
            )
        }
    }
    
    // MARK: - Limited store items

    func fetchLimitedStoreItems(for deviceId: String) async throws -> [LimitedStoreItemDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/limited_store_items"),
            resolvingAgainstBaseURL: false
        )!

        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "price_hearts.asc")
        ]

        let url = components.url!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        print("⚙️ fetchLimitedStoreItems start, deviceId =", deviceId)
        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw NSError(
                domain: "SupabaseLimitedStore",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"]
            )
        }

        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        print("📦 fetchLimitedStoreItems status =", http.statusCode)
        print("📦 fetchLimitedStoreItems raw body =", bodyStr)

        guard (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseLimitedStore",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки limited-товаров: \(bodyStr)"]
            )
        }

        let json = try JSONSerialization.jsonObject(with: data, options: [])
        guard let arr = json as? [[String: Any]] else {
            print("❌ limited_store_items: не массив объектов")
            return []
        }

        func parseDate(_ any: Any?) -> Date? {
            guard let s = any as? String else { return nil }
            print("⏱ parseDate raw =", s)

            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            let formats = [
                "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
                "yyyy-MM-dd'T'HH:mm:ssXXXXX",
                "yyyy-MM-dd HH:mm:ss.SSSXXXXX",
                "yyyy-MM-dd HH:mm:ssXXXXX",
                "yyyy-MM-dd'T'HH:mm:ss.SSSXXXX",
                "yyyy-MM-dd'T'HH:mm:ssXXXX",
                "yyyy-MM-dd HH:mm:ss.SSSXXXX",
                "yyyy-MM-dd HH:mm:ssXXXX"
            ]
            for fmt in formats {
                f.dateFormat = fmt
                if let d = f.date(from: s) {
                    print("⏱ parseDate matched format:", fmt, "->", d)
                    return d
                }
            }
            print("⚠️ parseDate FAILED for:", s)
            return nil
        }

        var result: [LimitedStoreItemDTO] = []

        for obj in arr {
            guard let id = obj["id"] as? String else { continue }

            let devId = obj["device_id"] as? String
            let title = (obj["title"] as? String) ?? ""
            let description = obj["description"] as? String
            let emoji = (obj["emoji"] as? String) ?? "❤️"
            let maxQuantity = obj["max_quantity"] as? Int
            let enabled = (obj["enabled"] as? Bool) ?? true

            var price: Int = 0
            if let p = obj["price_hearts"] as? Int {
                price = p
            } else if let s = obj["price_hearts"] as? String, let p = Int(s) {
                price = p
            }

            let startsAt = parseDate(obj["starts_at"])
            let endsAt = parseDate(obj["ends_at"])

            let dto = LimitedStoreItemDTO(
                id: id,
                deviceId: devId,
                title: title,
                description: description,
                priceHearts: price,
                emoji: emoji,
                maxQuantity: maxQuantity,
                enabled: enabled,
                startsAt: startsAt,
                endsAt: endsAt
            )

            result.append(dto)
        }

        print("📊 fetchLimitedStoreItems decoded manually count =", result.count)

        if !deviceId.isEmpty {
            let filtered = result.filter { dto in
                dto.deviceId == nil || dto.deviceId == deviceId
            }
            print("📊 fetchLimitedStoreItems filtered count =", filtered.count)
            return filtered
        } else {
            return result
        }
    }

    func saveLimitedStoreItem(_ item: LimitedStoreItemDTO) async throws {
        let deviceIdPart: String
        if let dev = item.deviceId, !dev.isEmpty {
            deviceIdPart = "\"\(jsonEscape(dev))\""
        } else {
            deviceIdPart = "null"
        }

        let startsAtPart: String
        if let start = item.startsAt {
            startsAtPart = "\"\(iso8601String(start))\""
        } else {
            startsAtPart = "null"
        }

        let endsAtPart: String
        if let end = item.endsAt {
            endsAtPart = "\"\(iso8601String(end))\""
        } else {
            endsAtPart = "null"
        }

        let bodyJson = """
        [
          {
            "id": "\(jsonEscape(item.id))",
            "device_id": \(deviceIdPart),
            "title": "\(jsonEscape(item.title))",
            "description": \(item.description != nil ? "\"\(jsonEscape(item.description!))\"" : "null"),
            "price_hearts": \(item.priceHearts),
            "emoji": "\(jsonEscape(item.emoji))",
            "max_quantity": \(item.maxQuantity != nil ? "\(item.maxQuantity!)" : "null"),
            "enabled": \(item.enabled ? "true" : "false"),
            "starts_at": \(startsAtPart),
            "ends_at": \(endsAtPart)
          }
        ]
        """

        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/limited_store_items"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "on_conflict", value: "id")
        ]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal, resolution=merge-duplicates", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15

        print("🔶 saveLimitedStoreItem body:", bodyJson)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("❌ saveLimitedStoreItem error:", body)
            throw NSError(
                domain: "SupabaseLimitedStoreSave",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось сохранить limited-товар: \(body)"]
            )
        }

        print("✅ saveLimitedStoreItem OK, status =", http.statusCode)
    }

    func deleteLimitedStoreItem(id: String) async throws {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/limited_store_items"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id)")
        ]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "DELETE"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseLimitedStoreDelete",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось удалить limited-товар"]
            )
        }
    }
    
    // MARK: - Комплименты (compliments)

    func fetchCompliments(for deviceId: String?) async throws -> [ComplimentDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/compliments"),
            resolvingAgainstBaseURL: false
        )!

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "id.asc")
        ]

        if let deviceId = deviceId, !deviceId.isEmpty {
            queryItems.append(URLQueryItem(name: "device_id", value: "eq.\(deviceId)"))
        }

        components.queryItems = queryItems

        let url = components.url!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseCompliments",
                          code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки комплиментов: \(body)"])
        }
        return try supabaseJSONDecoder.decode([ComplimentDTO].self, from: data)
    }

    func saveCompliment(_ compliment: ComplimentDTO) async throws {
        let deviceIdPart: String
        if let dev = compliment.deviceId, !dev.isEmpty {
            deviceIdPart = "\"\(jsonEscape(dev))\""
        } else {
            deviceIdPart = "null"
        }

        let bodyJson = """
        [
          {
            "id": "\(jsonEscape(compliment.id))",
            "device_id": \(deviceIdPart),
            "text": "\(jsonEscape(compliment.text))",
            "enabled": \(compliment.enabled ? "true" : "false")
          }
        ]
        """

        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/compliments"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal, resolution=merge-duplicates", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {

            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(
                domain: "SupabaseComplimentsSave",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось сохранить комплимент: \(body)"]
            )
        }
    }
    
    func deleteCompliment(id: String) async throws {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/compliments"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id)")
        ]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "DELETE"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseComplimentsDelete",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось удалить комплимент"]
            )
        }
    }
    
    // MARK: - Команды для приложения девушки

    func sendCommand(
        targetDeviceId: String,
        commandType: String,
        payload: [String: String]? = nil
    ) async throws {
        let payloadJsonString: String
        if let payload = payload, !payload.isEmpty {
            let parts = payload.map { key, value in
                "\"\(jsonEscape(key))\":\"\(jsonEscape(value))\""
            }
            payloadJsonString = "{\(parts.joined(separator: ","))}"
        } else {
            payloadJsonString = "null"
        }

        let bodyJson = """
        [
          {
            "target_device_id": "\(jsonEscape(targetDeviceId))",
            "command_type": "\(jsonEscape(commandType))",
            "payload": \(payloadJsonString)
          }
        ]
        """

        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/commands"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        // Диагностика: вернуть созданные строки (или увидеть ошибку), а не минимальный ответ
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        // Явно укажем public на всякий случай (обычно не нужно, но исключим фактор схемы)
        request.setValue("public", forHTTPHeaderField: "Content-Profile")
        request.setValue("public", forHTTPHeaderField: "Accept-Profile")
        request.timeoutInterval = 15

        print("🚀 sendCommand → POST /commands body:", bodyJson)
        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw NSError(
                domain: "SupabaseSendCommand",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"]
            )
        }

        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        print("📦 sendCommand status =", http.statusCode)
        print("📦 sendCommand headers =", http.allHeaderFields)
        if !bodyStr.isEmpty { print("📦 sendCommand raw body =", bodyStr) }

        guard (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseSendCommand",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось отправить команду: \(bodyStr)"])
        }

        // Доп. проверка: если вернулся пустой массив — значит вставленных строк 0 (обычно RLS/политики/гранты).
        if bodyStr.trimmingCharacters(in: .whitespacesAndNewlines) == "[]" {
            throw NSError(
                domain: "SupabaseSendCommand",
                code: 0,
                userInfo: [NSLocalizedDescriptionKey: "Команда не вставлена (пустой ответ). Проверьте права/политики/схему таблицы."]
            )
        }
    }
    
    // MARK: - Tasks

    func fetchTasks(for deviceId: String?) async throws -> [TaskDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/tasks"),
            resolvingAgainstBaseURL: false
        )!

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ]
        if let deviceId = deviceId, !deviceId.isEmpty {
            queryItems.append(URLQueryItem(name: "device_id", value: "eq.\(deviceId)"))
        }
        components.queryItems = queryItems

        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        print("⚙️ fetchTasks start, deviceId =", deviceId ?? "nil")
        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw NSError(
                domain: "SupabaseTasks",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"]
            )
        }

        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        print("📦 fetchTasks status =", http.statusCode)
        print("📦 fetchTasks raw body (first 500 chars) =", String(bodyStr.prefix(500)))

        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "SupabaseTasks",
                          code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки заданий: \(bodyStr)"])
        }

        let json = try JSONSerialization.jsonObject(with: data, options: [])
        guard let arr = json as? [[String: Any]] else {
            print("❌ tasks: не массив объектов")
            return []
        }

        func parseDate(_ any: Any?) -> Date? {
            guard let s = any as? String else { return nil }

            let iso1 = ISO8601DateFormatter()
            iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = iso1.date(from: s) { return d }
            let iso2 = ISO8601DateFormatter()
            iso2.formatOptions = [.withInternetDateTime]
            if let d = iso2.date(from: s) { return d }

            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            let formats = [
                "yyyy-MM-dd HH:mm:ss.SSSXXXXX",
                "yyyy-MM-dd HH:mm:ssXXXXX",
                "yyyy-MM-dd HH:mm:ss.SSSZ",
                "yyyy-MM-dd HH:mm:ssZ",
                "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
                "yyyy-MM-dd'T'HH:mm:ssXXXXX"
            ]
            for fmt in formats {
                f.dateFormat = fmt
                if let d = f.date(from: s) { return d }
            }
            return nil
        }

        func mapRepeat(isRepeatable: Bool?, interval: String?) -> TaskRepeatRule {
            guard isRepeatable == true, let raw = interval else { return .none }
            return TaskRepeatRule(rawValue: raw) ?? .none
        }

        var result: [TaskDTO] = []
        result.reserveCapacity(arr.count)

        for obj in arr {
            guard let id = obj["id"] as? String else { continue }

            let devId = obj["device_id"] as? String
            let title = (obj["title"] as? String) ?? ""
            let description = obj["description"] as? String
            let enabled = (obj["enabled"] as? Bool) ?? true

            let statusRaw = (obj["status"] as? String) ?? TaskStatus.notAccepted.rawValue
            let difficultyRaw = (obj["difficulty"] as? String) ?? TaskDifficulty.normal.rawValue

            let status = TaskStatus(rawValue: statusRaw) ?? .notAccepted
            let difficulty = TaskDifficulty(rawValue: difficultyRaw) ?? .normal

            let startsAt = parseDate(obj["starts_at"])
            let endsAt   = parseDate(obj["ends_at"])

            let isRepeatable = obj["is_repeatable"] as? Bool
            let repeatInterval = obj["repeat_interval"] as? String
            let repeatRule = mapRepeat(isRepeatable: isRepeatable, interval: repeatInterval)

            var reward: Int = 0
            if let r = obj["reward_hearts"] as? Int {
                reward = r
            } else if let s = obj["reward_hearts"] as? String, let r = Int(s) {
                reward = r
            }

            let dto = TaskDTO(
                id: id,
                deviceId: devId,
                title: title,
                description: description,
                enabled: enabled,
                status: status,
                difficulty: difficulty,
                repeatRule: repeatRule,
                startsAt: startsAt,
                endsAt: endsAt,
                rewardHearts: reward
            )
            result.append(dto)
        }

        print("📊 fetchTasks decoded manually count =", result.count)
        return result
    }
    
    func saveTask(_ task: TaskDTO) async throws {
        let deviceIdPart: String = (task.deviceId?.isEmpty == false) ? "\"\(jsonEscape(task.deviceId!))\"" : "null"

        let startsAtPart: String = task.startsAt != nil ? "\"\(iso8601String(task.startsAt!))\"" : "null"
        let endsAtPart: String = task.endsAt != nil ? "\"\(iso8601String(task.endsAt!))\"" : "null"

        let isRepeatable = task.repeatRule != .none
        let repeatIntervalPart: String = isRepeatable ? "\"\(task.repeatRule.rawValue)\"" : "null"

        let bodyJson = """
        [
          {
            "id": "\(jsonEscape(task.id))",
            "device_id": \(deviceIdPart),
            "title": "\(jsonEscape(task.title))",
            "description": \(task.description != nil ? "\"\(jsonEscape(task.description!))\"" : "null"),
            "enabled": \(task.enabled ? "true" : "false"),
            "status": "\(task.status.rawValue)",
            "difficulty": "\(task.difficulty.rawValue)",
            "starts_at": \(startsAtPart),
            "ends_at": \(endsAtPart),
            "is_repeatable": \(isRepeatable ? "true" : "false"),
            "repeat_interval": \(repeatIntervalPart),
            "next_available_at": null,
            "reward_hearts": \(task.rewardHearts)
          }
        ]
        """

        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/tasks"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "on_conflict", value: "id")]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal, resolution=merge-duplicates", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseTaskSave",
                          code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось сохранить задание: \(body)"])
        }
    }
    
    func updateTaskStatus(taskId: String, status: TaskStatus) async throws {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/tasks"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "id", value: "eq.\(taskId)")]

        let extraFields: String
        if status == .notAccepted {
            extraFields = """
            ,
            "accepted_at": null,
            "submitted_at": null,
            "completed_at": null
            """
        } else {
            extraFields = ""
        }

        let bodyJson = """
        { "status": "\(status.rawValue)"\(extraFields) }
        """

        var request = URLRequest(url: components.url!)
        request.httpMethod = "PATCH"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseTaskStatus",
                          code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось обновить статус: \(body)"])
        }
    }

    func deleteTask(id: String) async throws {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/tasks"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "id", value: "eq.\(id)")]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "DELETE"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseTaskDelete",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось удалить задание"]
            )
        }
    }

    // MARK: - Achievements (achievements, achievement_photos)

    func fetchAchievements(for deviceId: String) async throws -> [AchievementDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/achievements"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "device_id", value: "eq.\(deviceId)"),
            URLQueryItem(name: "order", value: "unlock_days.asc")
        ]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(
                domain: "SupabaseAchievementsFetch",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки достижений: \(body)"]
            )
        }

        // Ручной парсинг, чтобы корректно распарсить timestamptz
        let json = try JSONSerialization.jsonObject(with: data, options: [])
        guard let arr = json as? [[String: Any]] else { return [] }

        var result: [AchievementDTO] = []
        result.reserveCapacity(arr.count)

        for obj in arr {
            guard let id = obj["id"] as? String,
                  let deviceId = obj["device_id"] as? String,
                  let title = (obj["title"] as? String) ?? "" as String? else { continue }

            let description = obj["description"] as? String
            let enabled = (obj["enabled"] as? Bool) ?? true

            var unlockDays = 0
            if let v = obj["unlock_days"] as? Int { unlockDays = v }
            else if let s = obj["unlock_days"] as? String, let v = Int(s) { unlockDays = v }

            let photoPaths = obj["photo_paths"] as? [String] ?? []

            let createdAtRaw = obj["created_at"] as? String ?? ""
            let updatedAtRaw = obj["updated_at"] as? String ?? ""
            let createdAt = parseSupabaseTimestamp(createdAtRaw) ?? Date()
            let updatedAt = parseSupabaseTimestamp(updatedAtRaw) ?? Date()

            let dto = AchievementDTO(
                id: id,
                deviceId: deviceId,
                title: title,
                description: description,
                enabled: enabled,
                unlockDays: unlockDays,
                photoPaths: photoPaths,
                createdAt: createdAt,
                updatedAt: updatedAt
            )
            result.append(dto)
        }

        return result
    }

    func saveAchievement(_ achievement: AchievementDTO) async throws {
        // photo_paths как JSON-массив строк
        let photosArrayJson = "[\(achievement.photoPaths.map { "\"\(jsonEscape($0))\"" }.joined(separator: ","))]"
        let now = iso8601String(Date())

        let bodyJson = """
        [
          {
            "id": "\(jsonEscape(achievement.id))",
            "device_id": "\(jsonEscape(achievement.deviceId))",
            "title": "\(jsonEscape(achievement.title))",
            "description": \(achievement.description != nil ? "\"\(jsonEscape(achievement.description!))\"" : "null"),
            "enabled": \(achievement.enabled ? "true" : "false"),
            "unlock_days": \(achievement.unlockDays),
            "photo_paths": \(photosArrayJson),
            "updated_at": "\(now)",
            "created_at": "\(iso8601String(achievement.createdAt))"
          }
        ]
        """

        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/achievements"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "on_conflict", value: "id")
        ]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal, resolution=merge-duplicates", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(
                domain: "SupabaseAchievementSave",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось сохранить достижение: \(body)"]
            )
        }
    }

    func deleteAchievement(id: String) async throws {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/achievements"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id)")
        ]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "DELETE"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseAchievementDelete",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось удалить достижение"]
            )
        }
    }

    func fetchAchievementPhotos(for deviceId: String) async throws -> [AchievementPhotoDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/achievement_photos"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "device_id", value: "eq.\(deviceId)"),
            URLQueryItem(name: "order", value: "created_at.asc")
        ]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(
                domain: "SupabaseAchievementPhotosFetch",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки фото достижений: \(body)"]
            )
        }

        // Ручной парсинг, чтобы корректно распарсить timestamptz
        let json = try JSONSerialization.jsonObject(with: data, options: [])
        guard let arr = json as? [[String: Any]] else { return [] }

        var result: [AchievementPhotoDTO] = []
        result.reserveCapacity(arr.count)

        for obj in arr {
            guard let id = obj["id"] as? String,
                  let deviceId = obj["device_id"] as? String,
                  let path = obj["path"] as? String else { continue }

            let title = obj["title"] as? String
            let enabled = (obj["enabled"] as? Bool) ?? true
            let createdAtRaw = obj["created_at"] as? String ?? ""
            let createdAt = parseSupabaseTimestamp(createdAtRaw) ?? Date()

            let dto = AchievementPhotoDTO(
                id: id,
                deviceId: deviceId,
                path: path,
                title: title,
                enabled: enabled,
                createdAt: createdAt
            )
            result.append(dto)
        }

        return result
    }

    func saveAchievementPhoto(_ photo: AchievementPhotoDTO) async throws {
        let bodyJson = """
        [
          {
            "id": "\(jsonEscape(photo.id))",
            "device_id": "\(jsonEscape(photo.deviceId))",
            "path": "\(jsonEscape(photo.path))",
            "title": \(photo.title != nil ? "\"\(jsonEscape(photo.title!))\"" : "null"),
            "enabled": \(photo.enabled ? "true" : "false"),
            "created_at": "\(iso8601String(photo.createdAt))"
          }
        ]
        """

        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/achievement_photos"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal, resolution=merge-duplicates", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(
                domain: "SupabaseAchievementPhotoSave",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось сохранить фото достижения: \(body)"]
            )
        }
    }

    func deleteAchievementPhoto(id: String) async throws {
        // Сначала получаем информацию о фото чтобы узнать путь
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/achievement_photos"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id)"),
            URLQueryItem(name: "select", value: "path")
        ]

        var getRequest = URLRequest(url: components.url!)
        getRequest.httpMethod = "GET"
        getRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        getRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")

        let (getData, getResponse) = try await URLSession.shared.data(for: getRequest)
        if let getHttp = getResponse as? HTTPURLResponse,
           (200..<300).contains(getHttp.statusCode) {
            // Успешно получили ответ, продолжаем
            // Пытаемся получить путь из ответа
            if let photos = try? JSONSerialization.jsonObject(with: getData) as? [[String: Any]],
               let firstPhoto = photos.first,
               let photoPath = firstPhoto["path"] as? String {
                // Удаляем файл из Storage
                do {
                    try await deleteAchievementImageFromStorage(path: photoPath)
                } catch {
                    print("⚠️ Ошибка удаления файла из Storage: \(error.localizedDescription)")
                    // Продолжаем удаление записи из БД
                }
                
                // Удаляем также миниатюру из Storage
                let thumbnailPath = getThumbnailPath(photoPath)
                do {
                    try await deleteAchievementImageFromStorage(path: thumbnailPath)
                } catch {
                    print("⚠️ Ошибка удаления миниатюры из Storage: \(error.localizedDescription)")
                    // Продолжаем удаление записи из БД
                }
            }
        } else {
            print("⚠️ Не удалось получить информацию о фото для удаления из Storage")
            // Продолжаем удаление записи из БД без удаления файла
            // (файл останется в Storage, но запись будет удалена)
        }

        // Теперь удаляем запись из БД
        var delComponents = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/achievement_photos"),
            resolvingAgainstBaseURL: false
        )!
        delComponents.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id)")
        ]

        var request = URLRequest(url: delComponents.url!)
        request.httpMethod = "DELETE"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseAchievementPhotoDelete",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось удалить фото достижения"]
            )
        }
    }

    private func deleteAchievementImageFromStorage(path: String) async throws {
        let components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("storage/v1/object")
                .appendingPathComponent(ACHIEVEMENT_BUCKET)
                .appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )!

        var request = URLRequest(url: components.url!)
        request.httpMethod = "DELETE"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        
        if let session = try? await client.auth.session {
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        } else {
            request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        }
        
        request.timeoutInterval = 30

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseStorageDelete",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось удалить файл из Storage"]
            )
        }
    }

    // MARK: - Storage (achievement_photo)

    /// Загружает изображение в Storage в путь "{deviceId}/{fileName}".
    /// Возвращает относительный path (его же сохраняем в БД и используем для public URL).
    func uploadAchievementImage(data: Data, fileName: String, deviceId: String) async throws -> String {
        let relativePath = "\(deviceId)/\(fileName)"
        // /storage/v1/object/<bucket>/<path>
        // Используем upsert, чтобы можно было перезаписать при совпадении имени
        let url = SUPABASE_URL
            .appendingPathComponent("storage/v1/object")
            .appendingPathComponent(ACHIEVEMENT_BUCKET)
            .appendingPathComponent(relativePath)

        var request = URLRequest(url: url)
        request.httpMethod = "POST" // POST создаёт объект; с заголовком x-upsert можно перезаписывать
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")

        // IMPORTANT:
        // For Storage policies that allow `authenticated` (including anonymous sign-ins),
        // you must send the *user access token* in Authorization, not the anon key.
        // Otherwise Supabase treats the request as `anon` and you get 403.
        if let session = try? await client.auth.session {
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        } else {
            // fallback: request will be treated as anon
            request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        }

        request.setValue(mimeType(forFileName: fileName), forHTTPHeaderField: "Content-Type")
        request.setValue("true", forHTTPHeaderField: "x-upsert")
        request.timeoutInterval = 60

        // ВАЖНО: не устанавливаем request.httpBody, используем upload(for:from:)
        let (respData, response) = try await URLSession.shared.upload(for: request, from: data)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseStorageUpload", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"])
        }

        // 200/201/204 — ок
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: respData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseStorageUpload",
                          code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки файла: \(body)"])
        }

        return relativePath
    }
    
    private func getThumbnailPath(_ fullPath: String) -> String {
        let components = fullPath.split(separator: "/", maxSplits: 1)
        if components.count == 2 {
            let deviceId = String(components[0])
            let fileName = String(components[1])
            return "\(deviceId)/thumb_\(fileName)"
        }
        return fullPath
    }

    /// Публичный URL для изображения в public bucket.
    func publicURLForAchievementImage(path: String) -> URL? {
        // Нормализуем path: уберём ведущие "/" и возможный префикс "public/<bucket>/"
        var clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let unwantedPrefix = "public/\(ACHIEVEMENT_BUCKET)/"
        if clean.hasPrefix(unwantedPrefix) {
            clean.removeFirst(unwantedPrefix.count)
        }

        // https://<host>/storage/v1/object/public/<bucket>/<path>
        let base = SUPABASE_URL
            .appendingPathComponent("storage/v1/object/public")
            .appendingPathComponent(ACHIEVEMENT_BUCKET)

        // Корректно кодируем path-компоненты (вдруг в имени пробелы/юникод)
        var url = base
        for comp in clean.split(separator: "/") {
            url.appendPathComponent(String(comp))
        }
        return url
    }
    
    // MARK: - Пары (УСТАРЕЛО - используй PairAPIv2!)
    
    // ⚠️ СТАРЫЙ КОД УДАЛЕН
    // Используй PairAPIv2.swift для работы с парами!
    // PairAPIv2 содержит методы:
    // - ensureAppUser()
    // - fetchPairByOwnerUserId()
    // - createPair()
    // - joinPairByCode()
    // - fetchPairById()
    
    
    /// Создать новую пару и приглашение (УСТАРЕЛО)
    func createPairAndInviteCode(deviceId: String) async throws -> (pairId: String, memberId: String, inviteCode: String) {
        print("🔗 createPairAndInviteCode: начало для deviceId=\(deviceId)")
        
        // 1. Получаем или создаём app_user
        let userId = try await getOrCreateAppUser(deviceId: deviceId)
        print("🔗 createPairAndInviteCode: userId=\(userId)")
        
        // 2. Создаём новую пару
        let pairId = UUID().uuidString
        let bodyJson = """
        [
          {
            "id": "\(jsonEscape(pairId))",
            "created_by_user_id": "\(jsonEscape(userId))",
            "invite_code": null
          }
        ]
        """
        
        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15
        
        let (pairData, pairResponse) = try await URLSession.shared.data(for: request)
        guard let pairHttp = pairResponse as? HTTPURLResponse,
              (200..<300).contains(pairHttp.statusCode) else {
            let body = String(data: pairData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabasePairCreate",
                          code: (pairResponse as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось создать пару: \(body)"])
        }
        
        print("🔗 createPairAndInviteCode: пара создана, pairId=\(pairId)")
        
        // 3. Получаем invite_code (который сгенерировался через trigger)
        var getComponents = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
            resolvingAgainstBaseURL: false
        )!
        getComponents.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(pairId)"),
            URLQueryItem(name: "select", value: "invite_code")
        ]
        
        var getRequest = URLRequest(url: getComponents.url!)
        getRequest.httpMethod = "GET"
        getRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        getRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        
        let (codeData, codeResponse) = try await URLSession.shared.data(for: getRequest)
        guard let codeHttp = codeResponse as? HTTPURLResponse,
              (200..<300).contains(codeHttp.statusCode) else {
            throw NSError(domain: "SupabasePairCode",
                          code: (codeResponse as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось получить код приглашения"])
        }
        
        let codeJson = try JSONSerialization.jsonObject(with: codeData, options: [])
        guard let codeArr = codeJson as? [[String: Any]], let codeObj = codeArr.first,
              let inviteCode = codeObj["invite_code"] as? String else {
            throw NSError(domain: "SupabasePairCode",
                          code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось распарсить код приглашения"])
        }
        
        print("🔗 createPairAndInviteCode: код получен, inviteCode=\(inviteCode)")
        
        // 4. Добавляем первого участника в pair_members
        let memberId = UUID().uuidString
        let memberBodyJson = """
        [
          {
            "pair_id": "\(jsonEscape(pairId))",
            "user_id": "\(jsonEscape(userId))"
          }
        ]
        """
        
        var memberRequest = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_members"))
        memberRequest.httpMethod = "POST"
        memberRequest.httpBody = memberBodyJson.data(using: .utf8)
        memberRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        memberRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        memberRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        memberRequest.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        memberRequest.timeoutInterval = 15
        
        let (memberData, memberResponse) = try await URLSession.shared.data(for: memberRequest)
        guard let memberHttp = memberResponse as? HTTPURLResponse,
              (200..<300).contains(memberHttp.statusCode) else {
            let body = String(data: memberData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabasePairMember",
                          code: (memberResponse as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось добавить участника: \(body)"])
        }
        
        print("🔗 createPairAndInviteCode: участник добавлен, memberId=\(memberId)")
        
        return (pairId: pairId, memberId: memberId, inviteCode: inviteCode)
    }
    
    /// Подключиться к паре по коду
    func joinPairByCode(deviceId: String, code: String) async throws -> (pairId: String, memberId: String) {
        print("🔗 joinPairByCode: начало для deviceId=\(deviceId), code=\(code)")
        
        // 1. Получаем или создаём app_user
        let userId = try await getOrCreateAppUser(deviceId: deviceId)
        print("🔗 joinPairByCode: userId=\(userId)")
        
        // 2. Ищем пару по коду
        var pairComponents = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
            resolvingAgainstBaseURL: false
        )!
        pairComponents.queryItems = [
            URLQueryItem(name: "invite_code", value: "eq.\(code)"),
            URLQueryItem(name: "select", value: "id")
        ]
        
        var pairRequest = URLRequest(url: pairComponents.url!)
        pairRequest.httpMethod = "GET"
        pairRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        pairRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        
        let (pairData, pairResponse) = try await URLSession.shared.data(for: pairRequest)
        guard let pairHttp = pairResponse as? HTTPURLResponse,
              (200..<300).contains(pairHttp.statusCode) else {
            throw NSError(domain: "SupabasePairFind",
                          code: (pairResponse as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка подключения к серверу"])
        }
        
        let pairJson = try JSONSerialization.jsonObject(with: pairData, options: [])
        guard let pairArr = pairJson as? [[String: Any]], pairArr.count > 0 else {
            throw NSError(domain: "SupabasePairFind",
                          code: 404,
                          userInfo: [NSLocalizedDescriptionKey: "Код приглашения не найден или истёк"])
        }
        
        guard let pairObj = pairArr.first,
              let pairId = pairObj["id"] as? String else {
            throw NSError(domain: "SupabasePairFind",
                          code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка при распарсе ответа"])
        }
        
        print("🔗 joinPairByCode: пара найдена, pairId=\(pairId)")
        
        // 3. Добавляем пользователя в пару
        let memberId = UUID().uuidString
        let memberBodyJson = """
        [
          {
            "pair_id": "\(jsonEscape(pairId))",
            "user_id": "\(jsonEscape(userId))"
          }
        ]
        """
        
        var memberRequest = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_members"))
        memberRequest.httpMethod = "POST"
        memberRequest.httpBody = memberBodyJson.data(using: .utf8)
        memberRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        memberRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        memberRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        memberRequest.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        memberRequest.timeoutInterval = 15
        
        let (memberData, memberResponse) = try await URLSession.shared.data(for: memberRequest)
        guard let memberHttp = memberResponse as? HTTPURLResponse,
              (200..<300).contains(memberHttp.statusCode) else {
            let body = String(data: memberData, encoding: .utf8) ?? ""
            
            // Проверяем если ошибка "уникального ограничения" — может быть пользователь уже в паре
            if body.contains("duplicate key") || body.contains("uniq_user_one_pair") {
                throw NSError(domain: "SupabasePairJoin",
                              code: 409,
                              userInfo: [NSLocalizedDescriptionKey: "Вы уже состоите в паре"])
            }
            
            throw NSError(domain: "SupabasePairJoin",
                          code: (memberResponse as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось присоединиться к паре: \(body)"])
        }
        
        print("🔗 joinPairByCode: успешно присоединены, memberId=\(memberId)")
        
        return (pairId: pairId, memberId: memberId)
    }
    
    /// Проверить, есть ли пара для данного deviceId
    func fetchMyPair(deviceId: String) async throws -> (pairId: String, memberId: String)? {
        print("🔗 fetchMyPair: проверка для deviceId=\(deviceId)")
        
        // 1. Ищем app_user по device_id
        var userComponents = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"),
            resolvingAgainstBaseURL: false
        )!
        userComponents.queryItems = [
            URLQueryItem(name: "device_id", value: "eq.\(deviceId)"),
            URLQueryItem(name: "select", value: "id")
        ]
        
        var userRequest = URLRequest(url: userComponents.url!)
        userRequest.httpMethod = "GET"
        userRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        userRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        
        let (userData, userResponse) = try await URLSession.shared.data(for: userRequest)
        guard let userHttp = userResponse as? HTTPURLResponse,
              (200..<300).contains(userHttp.statusCode) else {
            return nil
        }
        
        let userJson = try JSONSerialization.jsonObject(with: userData, options: [])
        guard let userArr = userJson as? [[String: Any]], userArr.count > 0,
              let userObj = userArr.first,
              let userId = userObj["id"] as? String else {
            return nil
        }
        
        print("🔗 fetchMyPair: найден userId=\(userId)")
        
        // 2. Ищем пару по userId в pair_members
        var pairComponents = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_members"),
            resolvingAgainstBaseURL: false
        )!
        pairComponents.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(userId)"),
            URLQueryItem(name: "select", value: "pair_id")
        ]
        
        var pairRequest = URLRequest(url: pairComponents.url!)
        pairRequest.httpMethod = "GET"
        pairRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        pairRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        
        let (pairData, pairResponse) = try await URLSession.shared.data(for: pairRequest)
        guard let pairHttp = pairResponse as? HTTPURLResponse,
              (200..<300).contains(pairHttp.statusCode) else {
            return nil
        }
        
        let pairJson = try JSONSerialization.jsonObject(with: pairData, options: [])
        guard let pairArr = pairJson as? [[String: Any]], pairArr.count > 0,
              let pairObj = pairArr.first,
              let pairId = pairObj["pair_id"] as? String else {
            return nil
        }
        
        print("🔗 fetchMyPair: найдена пара pairId=\(pairId)")
        
        let memberId = UUID().uuidString
        return (pairId: pairId, memberId: memberId)
    }
    
    /// Получить или создать app_user по deviceId
    private func getOrCreateAppUser(deviceId: String) async throws -> String {
        print("🔗 getOrCreateAppUser: проверка для deviceId=\(deviceId)")
        
        // 1. Ищем существующего пользователя
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "device_id", value: "eq.\(deviceId)"),
            URLQueryItem(name: "select", value: "id")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "SupabaseAppUser",
                          code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка получения пользователя"])
        }
        
        let json = try JSONSerialization.jsonObject(with: data, options: [])
        if let arr = json as? [[String: Any]], arr.count > 0,
           let obj = arr.first,
           let userId = obj["id"] as? String {
            print("🔗 getOrCreateAppUser: найден userId=\(userId)")
            return userId
        }
        
        // 2. Создаём нового пользователя
        let userId = UUID().uuidString
        let bodyJson = """
        [
          {
            "id": "\(jsonEscape(userId))",
            "device_id": "\(jsonEscape(deviceId))",
            "role": null
          }
        ]
        """
        
        var createRequest = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/app_users"))
        createRequest.httpMethod = "POST"
        createRequest.httpBody = bodyJson.data(using: .utf8)
        createRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        createRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        createRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        createRequest.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        createRequest.timeoutInterval = 15
        
        let (createData, createResponse) = try await URLSession.shared.data(for: createRequest)
        guard let createHttp = createResponse as? HTTPURLResponse,
              (200..<300).contains(createHttp.statusCode) else {
            let body = String(data: createData, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseAppUserCreate",
                          code: (createResponse as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось создать пользователя: \(body)"])
        }
        
        print("🔗 getOrCreateAppUser: создан новый userId=\(userId)")
        return userId
    }
    
    /// Получить существующую пару пользователя или создать новую
    func getOrCreatePairWithCode(deviceId: String) async throws -> (pairId: String, inviteCode: String) {
        print("🔗 getOrCreatePairWithCode: проверка для deviceId=\(deviceId)")
        
        // 1. Получаем или создаём app_user
        let userId = try await getOrCreateAppUser(deviceId: deviceId)
        print("🔗 getOrCreatePairWithCode: userId=\(userId)")
        
        // 2. Проверяем, есть ли уже пара у этого пользователя
        var existingComponents = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_members"),
            resolvingAgainstBaseURL: false
        )!
        existingComponents.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(userId)"),
            URLQueryItem(name: "select", value: "pair_id")
        ]
        
        var existingRequest = URLRequest(url: existingComponents.url!)
        existingRequest.httpMethod = "GET"
        existingRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        existingRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        
        let (existingData, existingResponse) = try await URLSession.shared.data(for: existingRequest)
        if let existingHttp = existingResponse as? HTTPURLResponse,
           (200..<300).contains(existingHttp.statusCode) {
            let existingJson = try JSONSerialization.jsonObject(with: existingData, options: [])
            if let existingArr = existingJson as? [[String: Any]], existingArr.count > 0,
               let existingObj = existingArr.first,
               let existingPairId = existingObj["pair_id"] as? String {
                print("🔗 getOrCreatePairWithCode: найдена существующая пара, pairId=\(existingPairId)")
                
                // Получаем invite_code существующей пары
                var codeComponents = URLComponents(
                    url: SUPABASE_URL.appendingPathComponent("rest/v1/pairs"),
                    resolvingAgainstBaseURL: false
                )!
                codeComponents.queryItems = [
                    URLQueryItem(name: "id", value: "eq.\(existingPairId)"),
                    URLQueryItem(name: "select", value: "invite_code")
                ]
                
                var codeRequest = URLRequest(url: codeComponents.url!)
                codeRequest.httpMethod = "GET"
                codeRequest.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
                codeRequest.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
                
                let (codeData, codeResponse) = try await URLSession.shared.data(for: codeRequest)
                if let codeHttp = codeResponse as? HTTPURLResponse,
                   (200..<300).contains(codeHttp.statusCode) {
                    let codeJson = try JSONSerialization.jsonObject(with: codeData, options: [])
                    if let codeArr = codeJson as? [[String: Any]], let codeObj = codeArr.first,
                       let inviteCode = codeObj["invite_code"] as? String {
                        print("🔗 getOrCreatePairWithCode: найден существующий код, code=\(inviteCode)")
                        return (pairId: existingPairId, inviteCode: inviteCode)
                    }
                }
            }
        }
        
        // 3. Пары нет - создаём новую
        print("🔗 getOrCreatePairWithCode: пары не найдено, создаём новую")
        let result = try await createPairAndInviteCode(deviceId: deviceId)
        return (pairId: result.pairId, inviteCode: result.inviteCode)
    }
    
    // MARK: - Почта (pair_mail)
    
    /// Получить входящие письма
    func fetchInbox(pairId: String, myUserId: String) async throws -> [PairMailDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_mail"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "pair_id", value: "eq.\(pairId)"),
            URLQueryItem(name: "receiver_user_id", value: "eq.\(myUserId)"),
            URLQueryItem(name: "deleted_by_receiver", value: "eq.false"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        
        print("📬 fetchInbox: GET \(components.url?.absoluteString ?? "?")")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseMailInbox", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"])
        }
        
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseMailInbox", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки входящих: \(body)"])
        }
        
        let messages = try JSONDecoder().decode([PairMailDTO].self, from: data)
        print("📬 fetchInbox: получено \(messages.count) писем")
        return messages
    }
    
    /// Получить отправленные письма
    func fetchSent(pairId: String, myUserId: String) async throws -> [PairMailDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_mail"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "pair_id", value: "eq.\(pairId)"),
            URLQueryItem(name: "sender_user_id", value: "eq.\(myUserId)"),
            URLQueryItem(name: "deleted_by_sender", value: "eq.false"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        
        print("📤 fetchSent: GET \(components.url?.absoluteString ?? "?")")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseMailSent", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"])
        }
        
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseMailSent", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки отправленных: \(body)"])
        }
        
        let messages = try JSONDecoder().decode([PairMailDTO].self, from: data)
        print("📤 fetchSent: получено \(messages.count) писем")
        return messages
    }
    
    /// Отправить письмо
    func sendMail(pairId: String, senderUserId: String, receiverUserId: String, subject: String?, body: String) async throws {
        let messageId = UUID().uuidString
        let subjectPart = subject != nil ? "\"\(jsonEscape(subject!))\"" : "null"
        
        let bodyJson = """
        [
          {
            "id": "\(jsonEscape(messageId))",
            "pair_id": "\(jsonEscape(pairId))",
            "sender_user_id": "\(jsonEscape(senderUserId))",
            "receiver_user_id": "\(jsonEscape(receiverUserId))",
            "subject": \(subjectPart),
            "body": "\(jsonEscape(body))",
            "deleted_by_sender": false,
            "deleted_by_receiver": false
          }
        ]
        """
        
        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_mail"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15
        
        print("📮 sendMail: POST /pair_mail, messageId=\(messageId)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseMailSend", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"])
        }
        
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseMailSend", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка отправки письма: \(body)"])
        }
        
        print("✅ sendMail: письмо отправлено")
    }
    
    /// Отметить письмо как прочитанное
    func markRead(messageId: String) async throws {
        let now = iso8601String(Date())
        let bodyJson = """
        {"read_at": "\(now)"}
        """
        
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_mail"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(messageId)")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "PATCH"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15
        
        print("✓ markRead: messageId=\(messageId)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseMailRead", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"])
        }
        
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("⚠️ markRead error: \(body)")
            return // Не выбрасываем ошибку - это не критично
        }
    }
    
    /// Удалить письмо для текущего пользователя
    func deleteMailForMe(messageId: String, myUserId: String, isSender: Bool) async throws {
        let bodyJson: String
        if isSender {
            bodyJson = """
            {"deleted_by_sender": true}
            """
        } else {
            bodyJson = """
            {"deleted_by_receiver": true}
            """
        }
        
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("rest/v1/pair_mail"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(messageId)")
        ]
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = "PATCH"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15
        
        print("🗑 deleteMailForMe: messageId=\(messageId), isSender=\(isSender)")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseMailDelete", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"])
        }
        
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "SupabaseMailDelete", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Ошибка удаления письма: \(body)"])
        }
        
        print("✅ deleteMailForMe: письмо удалено")
    }
}
