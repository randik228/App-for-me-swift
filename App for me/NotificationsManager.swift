import Foundation
import UserNotifications

struct NotificationsManager {
    static let shared = NotificationsManager()

    private let userDefaults = UserDefaults.standard
    private let lastSeenKeyPrefix = "last_seen_event_id_"

    // Разрешение на уведомления
    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(
            options: [.alert, .badge, .sound]
        ) { granted, error in
            if let error = error {
                print("Notification auth error: \(error)")
            } else {
                print("Notification auth granted = \(granted)")
            }
        }
    }

    /// Вызываем каждый раз, когда у нас есть актуальный список events
    /// events – то, что ты уже получаешь из Supabase
    func handleNewEvents(_ events: [Event], trackedDeviceId: String?) {
        guard let trackedId = trackedDeviceId, !trackedId.isEmpty else {
            return
        }

        // Только события для выбранного устройства
        let deviceEvents = events.filter { $0.deviceId == trackedId }
        guard !deviceEvents.isEmpty else { return }

        let lastSeenKey = lastSeenKeyPrefix + trackedId

        // id у тебя String – пробуем в Int
        let lastSeenId = userDefaults.integer(forKey: lastSeenKey)

        let newEvents = deviceEvents.filter { event in
            (Int(event.id) ?? 0) > lastSeenId
        }

        guard !newEvents.isEmpty else { return }

        // отправляем нотификации по новым событиям, по порядку
        let sortedNew = newEvents.sorted {
            (Int($0.id) ?? 0) < (Int($1.id) ?? 0)
        }

        for event in sortedNew {
            sendNotification(for: event)
        }

        // обновляем "последний виденный id"
        if let maxId = sortedNew.compactMap({ Int($0.id) }).max() {
            userDefaults.set(maxId, forKey: lastSeenKey)
        }
    }

    private func sendNotification(for event: Event) {
        let content = UNMutableNotificationContent()
        content.title = event.friendlyTitle
        content.body = event.notificationBody
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "event-\(event.id)-\(UUID().uuidString)",
            content: content,
            trigger: nil // сразу
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("Failed to schedule notification: \(error)")
            }
        }
    }
}