import Foundation
import Combine

@MainActor
final class GirlHomeViewModel: ObservableObject {

    // MARK: - Опубликованные состояния

    @Published var isLoading = false
    @Published var errorMessage: String?

    // Дни вместе (с первого события)
    @Published var daysTogether: Int = 0

    // Баланс сердечек
    @Published var heartsBalance: Int = 0

    // Серия (streak) ежедневных входов
    @Published var currentStreak: Int = 0

    // Можно ли получить ежедневный бонус сегодня
    @Published var canClaimDaily: Bool = false

    // Можно ли получить бонус за 7-дневную серию
    @Published var canClaimWeeklyBonus: Bool = false

    // Уже нажата кнопка получения (анимация)
    @Published var claimingDaily = false
    @Published var claimingWeekly = false

    // Комплименты
    @Published var compliments: [ComplimentDTO] = []
    @Published var currentCompliment: ComplimentDTO?

    // Достижения
    @Published var achievements: [AchievementDTO] = []

    // Ближайшее незакрытое достижение
    var nextAchievement: AchievementDTO? {
        achievements
            .filter { $0.enabled && $0.unlockDays > daysTogether }
            .sorted { $0.unlockDays < $1.unlockDays }
            .first
    }

    // Прогресс к ближайшему достижению
    var achievementProgress: Double {
        guard let next = nextAchievement else { return 1.0 }
        // Находим предыдущее (уже открытое или 0)
        let prev = achievements
            .filter { $0.enabled && $0.unlockDays <= daysTogether }
            .sorted { $0.unlockDays > $1.unlockDays }
            .first?.unlockDays ?? 0
        let range = next.unlockDays - prev
        guard range > 0 else { return 0 }
        return min(max(Double(daysTogether - prev) / Double(range), 0), 1.0)
    }

    // MARK: - Приватные

    private let deviceId: String
    private var allEvents: [Event] = []

    init(deviceId: String) {
        self.deviceId = deviceId
    }

    // MARK: - Загрузка данных

    func load() async {
        isLoading = true
        errorMessage = nil
        print("🎀 GirlHomeViewModel.load: deviceId=\(deviceId)")

        do {
            // 1. Загружаем события
            let events = try await SupabaseClient.shared.fetchEvents(limit: 200)
            allEvents = events.filter { $0.deviceId == deviceId }

            // 2. Вычисляем метрики
            calculateMetrics()

            // 3. Загружаем достижения
            let fetchedAchievements = try await SupabaseClient.shared.fetchAchievements(for: deviceId)
            achievements = fetchedAchievements.filter { $0.enabled }

            // 4. Загружаем комплименты
            let fetched = try await SupabaseClient.shared.fetchCompliments(for: deviceId)
            compliments = fetched.filter { $0.enabled }

            // 5. Показываем случайный комплимент
            pickRandomCompliment()

        } catch is CancellationError {
            // Задача отменена (например при pull-to-refresh) — просто игнорируем
            print("⚠️ GirlHomeViewModel.load: задача отменена, игнорируем")
            isLoading = false
            return
        } catch {
            // Игнорируем NSURLError cancelled (-999)
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                print("⚠️ GirlHomeViewModel.load: запрос отменён (-999), игнорируем")
                isLoading = false
                return
            }
            errorMessage = error.localizedDescription
            print("❌ GirlHomeViewModel.load error: \(error)")
        }

        isLoading = false
    }

    // MARK: - Вычисление метрик

    private func calculateMetrics() {
        // Баланс — берём из последнего события с new_balance
        heartsBalance = allEvents.compactMap { $0.lastKnownBalance }.first ?? 0

        // Дни вместе — по дате самого первого события
        if let oldestEvent = allEvents.last {
            let ts = parseDate(oldestEvent.createdAt) ?? Date()
            let days = Calendar.current.dateComponents([.day], from: ts, to: Date()).day ?? 0
            daysTogether = max(days, 0)
        }

        // Серия — из последнего daily_claim
        let dailyClaims = allEvents.filter { $0.eventType == "daily_claim" }
        currentStreak = dailyClaims.compactMap { $0.lastKnownStreak }.first ?? 0

        // Можно ли клеймить сегодня?
        canClaimDaily = !hasClaimedToday()

        // Бонус за 7 дней
        canClaimWeeklyBonus = currentStreak >= 7 && canClaimDaily

        print("🎀 metrics: balance=\(heartsBalance), streak=\(currentStreak), canClaim=\(canClaimDaily), weeklyBonus=\(canClaimWeeklyBonus)")
    }

    private func hasClaimedToday() -> Bool {
        let dailyClaims = allEvents.filter { $0.eventType == "daily_claim" }
        guard let last = dailyClaims.first else { return false }
        guard let date = parseDate(last.createdAt) else { return false }
        return Calendar.current.isDateInToday(date)
    }

    // MARK: - Вспомогательный парсер дат

    private func parseDate(_ string: String) -> Date? {
        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd HH:mm:ss.SSSSSSXXXXX",
            "yyyy-MM-dd HH:mm:ssXXXXX",
            "yyyy-MM-dd HH:mm:ss.SSSSSSZ",
            "yyyy-MM-dd HH:mm:ssZ"
        ]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in formats {
            f.dateFormat = fmt
            if let d = f.date(from: string) { return d }
        }
        return nil
    }

    // MARK: - Ежедневный бонус

    func claimDailyBonus() async {
        guard canClaimDaily, !claimingDaily else { return }
        claimingDaily = true
        print("🎀 claimDailyBonus: streak=\(currentStreak)")

        let newStreak = currentStreak + 1
        let newBalance = heartsBalance + 1

        do {
            try await SupabaseClient.shared.insertEvent(
                deviceId: deviceId,
                eventType: "daily_claim",
                payload: [
                    "streak": "\(newStreak)",
                    "new_balance": "\(newBalance)"
                ]
            )
            print("✅ daily_claim вставлен: streak=\(newStreak), balance=\(newBalance)")
            // Перезагружаем данные
            await load()
        } catch {
            errorMessage = error.localizedDescription
            print("❌ claimDailyBonus error: \(error)")
        }
        claimingDaily = false
    }

    // MARK: - Бонус за 7-дневную серию

    func claimWeeklyBonus() async {
        guard canClaimWeeklyBonus, !claimingWeekly else { return }
        claimingWeekly = true
        print("🎀 claimWeeklyBonus: streak сбрасывается")

        let newBalance = heartsBalance + 3

        do {
            // Записываем событие получения еженедельного бонуса
            try await SupabaseClient.shared.insertEvent(
                deviceId: deviceId,
                eventType: "weekly_bonus",
                payload: [
                    "streak_reset": "true",
                    "bonus_hearts": "3",
                    "new_balance": "\(newBalance)"
                ]
            )
            // Сбрасываем streak через daily_claim с streak=0
            try await SupabaseClient.shared.insertEvent(
                deviceId: deviceId,
                eventType: "daily_claim",
                payload: [
                    "streak": "0",
                    "new_balance": "\(newBalance)"
                ]
            )
            print("✅ weekly_bonus: +3 сердечки, streak сброшен, balance=\(newBalance)")
            await load()
        } catch {
            errorMessage = error.localizedDescription
            print("❌ claimWeeklyBonus error: \(error)")
        }
        claimingWeekly = false
    }

    // MARK: - Комплименты

    func pickRandomCompliment() {
        guard !compliments.isEmpty else {
            currentCompliment = nil
            return
        }
        // Если уже показан, выбираем другой
        if compliments.count > 1, let current = currentCompliment {
            let filtered = compliments.filter { $0.id != current.id }
            currentCompliment = filtered.randomElement()
        } else {
            currentCompliment = compliments.randomElement()
        }
    }
}
