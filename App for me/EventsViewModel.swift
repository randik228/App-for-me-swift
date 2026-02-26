import Foundation
import Combine

@MainActor
final class EventsViewModel: ObservableObject {

    // MARK: - Опубликованные свойства
    @Published var events: [Event] = []
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    // deviceId из UserDefaults (UUID формат — для auth)
    let myDeviceId: String

    @Published private(set) var partnerDeviceId: String? = nil

    init() {
        self.myDeviceId = UserDefaults.standard.string(forKey: "deviceId") ?? ""
        let savedPartner = UserDefaults.standard.string(forKey: "pair_partner_device_id")
        self.partnerDeviceId = (savedPartner?.isEmpty == false) ? savedPartner : nil

        NotificationCenter.default.addObserver(
            forName: .partnerDeviceIdUpdated,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.refreshPartnerDeviceId() }
        }
    }

    func refreshPartnerDeviceId() {
        let savedPartner = UserDefaults.standard.string(forKey: "pair_partner_device_id")
        let newPartner = (savedPartner?.isEmpty == false) ? savedPartner : nil
        if newPartner != partnerDeviceId {
            partnerDeviceId = newPartner
            print("📍 EventsViewModel: partnerDeviceId=\(newPartner ?? "nil")")
        }
    }

    // MARK: - Загрузка событий
    func loadEvents() async {
        isLoading = true
        errorMessage = nil
        // Обновляем partnerDeviceId перед загрузкой
        refreshPartnerDeviceId()
        do {
            let fetched = try await SupabaseClient.shared.fetchEvents(limit: 200)
            self.events = fetched
            NotificationsManager.shared.handleNewEvents(fetched, trackedDeviceId: myDeviceId)
        } catch {
            // Игнорируем ошибки отмены
            if (error as NSError).code == NSURLErrorCancelled { isLoading = false; return }
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Дни вместе
    var daysTogether: Int {
        PairStateManager.shared.daysTogether
    }

    // MARK: - События для списка — только партнёр
    var myAndPartnerEvents: [Event] {
        guard let pid = partnerDeviceId, !pid.isEmpty else {
            return [] // партнёр не подключён — ничего не показываем
        }
        return events.filter { $0.deviceId == pid }
    }

    // События партнёра
    var partnerEvents: [Event] {
        guard let pid = partnerDeviceId, !pid.isEmpty else { return [] }
        return events.filter { $0.deviceId == pid }
    }

    // MARK: - Для дашборда (только партнёр)
    var lastDailyClaim: Event? {
        partnerEvents.first(where: { $0.eventType == "daily_claim" })
    }

    var lastPurchase: Event? {
        partnerEvents.first(where: { $0.eventType == "purchase" })
    }

    var dailyClaimsCount: Int {
        partnerEvents.filter { $0.eventType == "daily_claim" }.count
    }

    var purchasesCount: Int {
        partnerEvents.filter { $0.eventType == "purchase" }.count
    }

    var latestHeartsBalance: Int? {
        partnerEvents.compactMap { $0.lastKnownBalance }.first
    }

    var latestStreak: Int? {
        partnerEvents.compactMap { $0.lastKnownStreak }.first
    }

    // MARK: - Лейбл устройства
    func deviceLabel(for deviceId: String) -> String {
        if let pid = partnerDeviceId, !pid.isEmpty, deviceId == pid { return "Партнёр" }
        return "Я"
    }
}
