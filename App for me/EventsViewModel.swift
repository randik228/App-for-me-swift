import Foundation
import Combine

import Foundation

@MainActor
final class EventsViewModel: ObservableObject {
    
    init() {
        let defaults = UserDefaults.standard

        // загружаем отслеживаемый deviceId
        self.trackedDeviceId = defaults.string(forKey: "trackedDeviceId")

        // загружаем имена устройств
        if let data = defaults.data(forKey: "deviceNames"),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            self.deviceNames = decoded
        } else {
            self.deviceNames = [:]
        }
    }
    
    @Published var events: [Event] = []
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    /// можно будет задать фильтр по deviceId, если устройств станет больше одного
    @Published var deviceFilter: String? = nil

    // MARK: - Публичные методы

    func loadEvents() async {
        isLoading = true
        errorMessage = nil

        do {
            var fetched = try await SupabaseClient.shared.fetchEvents(limit: 100)

            // то, что сейчас выбрано в фильтре (устройство)
            let filterDeviceId = deviceFilter

            // если выбран фильтр по устройству — сразу фильтруем список
            if let filter = filterDeviceId, !filter.isEmpty {
                fetched = fetched.filter { $0.deviceId == filter }
            }

            // обновляем события для UI
            self.events = fetched

            // 🔔 уведомления — только по отслеживаемому устройству из настроек
            NotificationsManager.shared.handleNewEvents(
                fetched,
                trackedDeviceId: trackedDeviceId
            )

        } catch {
            self.errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    // MARK: - Аггрегированная инфа для дашборда

    // Дата начала отношений (как и в Android)
    private let relationshipStartDate: Date = {
        var comps = DateComponents()
        comps.year = 2025
        comps.month = 11
        comps.day = 2
        return Calendar.current.date(from: comps) ?? Date()
    }()

    /// Сколько дней вы встречаетесь (включая сегодняшний)
    var daysTogether: Int {
        let now = Date()
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.day], from: relationshipStartDate, to: now)
        let rawDays = (comps.day ?? 0) + 1
        return max(rawDays, 1)
    }
    
    var trackedDeviceDisplayName: String {
        if let id = trackedDeviceId {
            return deviceName(for: id)
        } else {
            return "Все устройства"
        }
    }
    
    /// События для сводки: либо только отслеживаемого устройства, либо все
    private var dashboardEvents: [Event] {
        if let tracked = trackedDeviceId, !tracked.isEmpty {
            return events.filter { $0.deviceId == tracked }
        } else {
            return events
        }
    }

    var lastEvent: Event? {
        dashboardEvents.first
    }

    var lastDailyClaim: Event? {
        dashboardEvents.first(where: { $0.eventType == "daily_claim" })
    }

    var lastPurchase: Event? {
        dashboardEvents.first(where: { $0.eventType == "purchase" })
    }

    var dailyClaimsCount: Int {
        dashboardEvents.filter { $0.eventType == "daily_claim" }.count
    }

    var purchasesCount: Int {
        dashboardEvents.filter { $0.eventType == "purchase" }.count
    }

    /// Последний известный баланс по отслеживаемому устройству
    var latestHeartsBalance: Int? {
        dashboardEvents.compactMap { $0.lastKnownBalance }.first
    }

    /// Последняя известная длина серии (streak) по отслеживаемому устройству
    var latestStreak: Int? {
        dashboardEvents.compactMap { $0.lastKnownStreak }.first
    }
    
    // MARK: - Настройки (имена устройств и отслеживаемое устройство)

    @Published var trackedDeviceId: String? {
        didSet {
            UserDefaults.standard.set(trackedDeviceId, forKey: "trackedDeviceId")
        }
    }

    @Published var deviceNames: [String: String] {
        didSet {
            if let data = try? JSONEncoder().encode(deviceNames) {
                UserDefaults.standard.set(data, forKey: "deviceNames")
            }
        }
    }

    /// Все deviceId, которые вообще встречались в событиях
    var allDeviceIds: [String] {
        Array(Set(events.map { $0.deviceId })).sorted()
    }

    func deviceName(for id: String) -> String {
        deviceNames[id] ?? id
    }

    func setDeviceName(_ name: String, for id: String) {
        var dict = deviceNames
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            dict.removeValue(forKey: id) // пустое имя — считаем, что хотим сбросить
        } else {
            dict[id] = trimmed
        }
        deviceNames = dict
    }

    var trackedDeviceName: String? {
        guard let id = trackedDeviceId else { return nil }
        return deviceName(for: id)
    }
}
