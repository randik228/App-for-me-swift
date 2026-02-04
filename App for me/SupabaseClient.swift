//
//  SupabaseClient.swift
//  App for me
//
//  Created by Alex on 03.12.2025.
//

import Foundation

// ❗ СЮДА ВСТАВЬ СВОИ URL И КЛЮЧ ИЗ SUPABASE
private let SUPABASE_URL = URL(string: "https://koyqeszgpnczmluqbueo.supabase.co")!
private let SUPABASE_ANON_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImtveXFlc3pncG5jem1sdXFidWVvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjQ2NTU0NTEsImV4cCI6MjA4MDIzMTQ1MX0.J8TCpcbbvET9xifPEHaLlE-fazQiK5XQokXS_niPb7c"  // anon public key

// Настройка JSON-декодера
private let supabaseJSONDecoder: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    decoder.dateDecodingStrategy = .iso8601 // если будем парсить даты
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
    let id: String               // text / uuid в Supabase
    var deviceId: String?        // 👈 НОВОЕ
    var title: String
    var description: String?
    var priceHearts: Int
    var emoji: String
    var maxQuantity: Int?
    var enabled: Bool
}

// MARK: - Лимитированные товары (limited_store_items)

struct LimitedStoreItemDTO: Identifiable, Decodable {
    let id: String               // text / uuid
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
            // 1) ISO 8601 c 'T' и миллисекундами
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = iso.date(from: s) { return d }

            // 2) "yyyy-MM-dd HH:mm:ss.SSSZ"
            let f1 = DateFormatter()
            f1.locale = Locale(identifier: "en_US_POSIX")
            f1.timeZone = TimeZone(secondsFromGMT: 0)
            f1.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSZ"
            if let d = f1.date(from: s) { return d }

            // 3) "yyyy-MM-dd HH:mm:ssZ"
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

// Приводим rawValue к значениям в БД
enum TaskStatus: String, Codable, CaseIterable {
    case notAccepted = "not_accepted"   // не принято
    case inProgress  = "in_progress"    // в процессе
    case inReview    = "in_review"      // на проверке
    case done        = "completed"      // выполнено (в БД 'completed')
}

// Приводим rawValue к значениям в БД (совпадают)
enum TaskDifficulty: String, Codable, CaseIterable {
    case easy = "easy"
    case normal = "normal"
    case hard = "hard"
}

// На стороне БД нет "none", но в приложении удобно иметь .none.
// Для соответствия БД меняем rawValue на значения enum task_repeat_interval.
enum TaskRepeatRule: String, Codable, CaseIterable {
    case none      = "none"   // локальная заглушка (в БД repeat_interval = null, is_repeatable = false)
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
    var deviceId: String?          // как и везде
    var title: String
    var description: String?
    var enabled: Bool

    var status: TaskStatus
    var difficulty: TaskDifficulty
    var repeatRule: TaskRepeatRule

    var startsAt: Date?
    var endsAt: Date?

    var rewardHearts: Int = 0      // 👈 default to keep older call sites compiling

    enum CodingKeys: String, CodingKey {
        case id
        case deviceId = "device_id"
        case title
        case description
        case enabled
        case status
        case difficulty
        // repeat_rule в БД нет — оставляем только для совместимости DTO, но не используем при сети
        case repeatRule = "repeat_rule"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case rewardHearts = "reward_hearts"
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
        case "daily_claim":
            return "Ежедневный бонус"
        case "purchase":
            return "Покупка награды"
        case "remote_adjust":
            return "Изменение сердечек"
        case "task_reward":
            return "Награда за задание"
        case "debug_app_start":
            return "Запуск приложения"
        default:
            return "Активность в приложении"
        }
    }

    /// Нормальное описание на основе payload, без ключей new_balance / item_id
    var friendlyDescription: String? {
        switch eventType {
        case "daily_claim":
            let balance = payloadValue("new_balance")
            let streak = payloadValue("streak")

            var parts: [String] = []

            if let balance = balance {
                parts.append("Баланс: \(balance) ❤️")
            }
            if let streak = streak {
                // без заморочек с падежами
                parts.append("Серия: \(streak) дней подряд")
            }

            return parts.isEmpty ? nil : parts.joined(separator: " · ")

        case "purchase":
            let title = payloadValue("item_title") ?? payloadValue("item_id")
            let price = payloadValue("price_hearts")
            let balance = payloadValue("new_balance")

            var text = ""

            if let title = title {
                text = "Куплена награда «\(title)»"
            } else {
                text = "Покупка награды"
            }

            var details: [String] = []
            if let price = price {
                details.append("−\(price) ❤️")
            }
            if let balance = balance {
                details.append("баланс: \(balance) ❤️")
            }

            if !details.isEmpty {
                text += " (\(details.joined(separator: ", ")))"
            }

            return text

        case "task_reward":
            let title = payloadValue("task_title")
            let delta = payloadValue("delta")
            var text = "Награда за задание"
            if let title = title, !title.isEmpty {
                text += " «\(title)»"
            }
            if let delta = delta {
                text += ": +\(delta) ❤️"
            }
            return text

        default:
            return nil
        }
    }
    
    /// Текст для push / локального уведомления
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
    
    /// Красиво отображаем дату в локальном часовом поясе устройства
    var formattedCreatedAt: String {
        if let d = parseSupabaseTimestamp(createdAt) {
            return formatLocalDateTime(d)
        }
        // fallback, если вдруг формат неожиданный
        if createdAt.count >= 16 {
            return createdAt
                .prefix(16)
                .replacingOccurrences(of: "T", with: " ")
        }
        return createdAt
    }
    
    /// Последний известный баланс сердечек из этого события (если есть)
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
    
    // MARK: - Внутренний помощник

    private func payloadValue(_ key: String) -> String? {
        guard let dict = payload else { return nil }
        // dict[key] имеет тип String??, поэтому разворачиваем дважды
        if let v = dict[key] {
            return v
        }
        return nil
    }
}

// MARK: - Клиент Supabase

final class SupabaseClient {
    static let shared = SupabaseClient()
    private init() {}

    // MARK: - События

    /// Загружает последние N событий из таблицы events
    func fetchEvents(limit: Int = 50) async throws -> [Event] {
        // GET /rest/v1/events?select=*&order=created_at.desc&limit=50
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/events"),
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
            throw NSError(
                domain: "SupabaseClient",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Неизвестный ответ от сервера"]
            )
        }

        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(
                domain: "SupabaseClient",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Supabase error \(http.statusCode): \(body)"]
            )
        }

        let events = try supabaseJSONDecoder.decode([Event].self, from: data)
        return events
    }

    /// Вставка события в таблицу events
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

        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("/rest/v1/events"))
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

    /// Создать событие награды за задание (без пересчёта баланса на клиенте)
    func awardTaskReward(for task: TaskDTO) async throws {
        guard let deviceId = task.deviceId, !deviceId.isEmpty else { return }
        guard task.rewardHearts > 0 else { return }

        let payload: [String: String] = [
            "delta": "\(task.rewardHearts)",
            "task_id": task.id,
            "task_title": task.title
        ]

        try await insertEvent(deviceId: deviceId, eventType: "task_reward", payload: payload)
    }

    // MARK: - Магазин (store_items)

    func fetchStoreItems(for deviceId: String?) async throws -> [StoreItemDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/store_items"),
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
            throw NSError(
                domain: "SupabaseStore",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Unknown HTTP response"]
            )
        }

        let bodyStr = String(data: data, encoding: .utf8) ?? ""
        print("📦 fetchStoreItems status =", http.statusCode)
        print("📦 fetchStoreItems raw body =", bodyStr)

        guard (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseStore",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки товаров: \(bodyStr)"]
            )
        }

        let allItems = try supabaseJSONDecoder.decode([StoreItemDTO].self, from: data)
        print("📊 fetchStoreItems decoded count =", allItems.count)

        // фильтрация уже в приложении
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

        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("/rest/v1/store_items"))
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
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/store_items"),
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
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/limited_store_items"),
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

        // ---- РУЧНОЙ ПАРСИНГ JSON ----
        let json = try JSONSerialization.jsonObject(with: data, options: [])
        guard let arr = json as? [[String: Any]] else {
            print("❌ limited_store_items: не массив объектов")
            return []
        }

        func parseDate(_ any: Any?) -> Date? {
            guard let s = any as? String else { return nil }

            // Просто на всякий логнем, чтобы видеть, что именно нам прилетает
            print("⏱ parseDate raw =", s)

            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)

            // Набор форматов, которые покрывают:
            //  - T или пробел между датой и временем
            //  - с миллисекундами и без
            //  - таймзона "+00:00", "+0000" или "+00"
            let formats = [
                "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", // 2025-12-20T14:39:18.169+00:00
                "yyyy-MM-dd'T'HH:mm:ssXXXXX",     // 2025-12-22T15:35:00+00:00
                "yyyy-MM-dd HH:mm:ss.SSSXXXXX",   // 2025-12-20 14:22:03.320+00:00
                "yyyy-MM-dd HH:mm:ssXXXXX",
                "yyyy-MM-dd'T'HH:mm:ss.SSSXXXX",  // 2025-12-20T14:22:03.32+00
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

            // price_hearts может прийти как Int или как String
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

        // фильтрация по устройству уже в приложении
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
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/limited_store_items"),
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
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/limited_store_items"),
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
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/compliments"),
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

        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("/rest/v1/compliments"))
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
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/compliments"),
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

    /// Отправка команды в таблицу `commands`
    /// targetDeviceId — её device_id (например, DEV-....)
    /// commandType — строковый код команды (напр. "love_pulse", "grant_hearts", "show_reminder")
    /// payload — простые пары ключ-значение (строки), которые потом прочитает Android-приложение
    func sendCommand(
        targetDeviceId: String,
        commandType: String,
        payload: [String: String]? = nil
    ) async throws {
        let payloadJsonString: String
        if let payload = payload, !payload.isEmpty {
            // Собираем JSON-объект вида {"key":"value", ...}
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

        var request = URLRequest(url: SUPABASE_URL.appendingPathComponent("/rest/v1/commands"))
        request.httpMethod = "POST"
        request.httpBody = bodyJson.data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw NSError(
                domain: "SupabaseSendCommand",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Не удалось отправить команду"]
            )
        }
    }
    
    // MARK: - Tasks

    func fetchTasks(for deviceId: String?) async throws -> [TaskDTO] {
        var components = URLComponents(
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/tasks"),
            resolvingAgainstBaseURL: false
        )!

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ]
        if let deviceId = deviceId, !deviceId.isEmpty {
            queryItems.append(URLQueryItem(name: "device_id", value: "eq.\(deviceId)"))
        }
        // УБРАНО: queryItems.append(URLQueryItem(name: "enabled", value: "eq.true"))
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

        // Ручной парсинг
        let json = try JSONSerialization.jsonObject(with: data, options: [])
        guard let arr = json as? [[String: Any]] else {
            print("❌ tasks: не массив объектов")
            return []
        }

        func parseDate(_ any: Any?) -> Date? {
            guard let s = any as? String else { return nil }

            // Сначала ISO8601
            let iso1 = ISO8601DateFormatter()
            iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = iso1.date(from: s) { return d }
            let iso2 = ISO8601DateFormatter()
            iso2.formatOptions = [.withInternetDateTime]
            if let d = iso2.date(from: s) { return d }

            // Затем варианты с пробелом/разными зонами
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

            // Новая схема повторяемости
            let isRepeatable = obj["is_repeatable"] as? Bool
            let repeatInterval = obj["repeat_interval"] as? String
            let repeatRule = mapRepeat(isRepeatable: isRepeatable, interval: repeatInterval)

            // reward_hearts может прийти как Int или как String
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

        // Маппинг повторяемости на поля БД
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
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/tasks"),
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
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/tasks"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "id", value: "eq.\(taskId)")]

        // Если переводим в not_accepted — обнуляем связанные временные поля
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
            url: SUPABASE_URL.appendingPathComponent("/rest/v1/tasks"),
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
}

// Хелпер остаётся один раз вне класса
private func jsonEscape(_ s: String) -> String {
    s.replacingOccurrences(of: "\"", with: "\\\"")
}

private func iso8601String(_ date: Date) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: date)
}

// MARK: - Time helpers (UTC in DB → local on screen)

/// Supabase/Postgres может отдавать timestamps в разных строковых форматах.
/// Парсим максимально терпимо и возвращаем абсолютный момент времени (Date).
private func parseSupabaseTimestamp(_ raw: String) -> Date? {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return nil }

    // ISO 8601: 2025-12-20T14:39:18.169Z / 2025-12-23T15:22:00+00:00
    let iso1 = ISO8601DateFormatter()
    iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = iso1.date(from: s) { return d }

    let iso2 = ISO8601DateFormatter()
    iso2.formatOptions = [.withInternetDateTime]
    if let d = iso2.date(from: s) { return d }

    // Форматы с пробелом вместо 'T' и таймзоной вида +00, +0000, +00:00
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)

    // Z/ZZZZZ/X/XXXXX покрывают +0000 / +00:00 / +00
    let formats = [
        "yyyy-MM-dd HH:mm:ss.SSSXXXXX", // 2025-12-20 14:39:18.169+00:00
        "yyyy-MM-dd HH:mm:ssXXXXX",     // 2025-12-25 14:59:00+00:00
        "yyyy-MM-dd HH:mm:ss.SSSX",     // 2025-12-20 14:39:18.169+00
        "yyyy-MM-dd HH:mm:ssX",         // 2025-12-25 14:59:00+00
        "yyyy-MM-dd HH:mm:ss.SSSZ",     // 2025-12-20 14:39:18.169+0000
        "yyyy-MM-dd HH:mm:ssZ"          // 2025-12-25 14:59:00+0000
    ]

    for fmt in formats {
        f.dateFormat = fmt
        if let d = f.date(from: s) { return d }
    }

    return nil
}

/// Форматируем Date в локальном часовом поясе устройства (чтобы на экране было «как у тебя»)
private func formatLocalDateTime(_ date: Date) -> String {
    let df = DateFormatter()
    df.locale = Locale.current
    df.timeZone = TimeZone.current
    df.dateFormat = "dd.MM.yyyy HH:mm" // можно поменять под себя
    return df.string(from: date)
}
