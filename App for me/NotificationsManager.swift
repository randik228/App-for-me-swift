//
//  NotificationsManager.swift
//  App for me
//
//  Created by Alex on 17.12.2025.
//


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
        // 1. Должно быть выбрано отслеживаемое устройство
        guard let trackedId = trackedDeviceId, !trackedId.isEmpty else {
            print("NotificationsManager: trackedDeviceId is nil/empty")
            return
        }

        // 2. Берём только события этого устройства
        let deviceEvents = events.filter { $0.deviceId == trackedId }
        guard !deviceEvents.isEmpty else {
            print("NotificationsManager: no events for device \(trackedId)")
            return
        }

        let lastSeenKey = lastSeenKeyPrefix + trackedId
        let lastSeenCreatedAt = userDefaults.string(forKey: lastSeenKey)

        // 3. Сортируем по дате (от старых к новым)
        let sorted = deviceEvents.sorted { $0.createdAt < $1.createdAt }

        // 4. Фильтруем только события "после" последнего увиденного
        let newEvents: [Event]
        if let lastSeenCreatedAt = lastSeenCreatedAt {
            newEvents = sorted.filter { $0.createdAt > lastSeenCreatedAt }
        } else {
            // если ещё ни одно событие не видели — берём только самое последнее,
            // чтобы не заспамить 19 пушами сразу
            if let last = sorted.last {
                newEvents = [last]
            } else {
                newEvents = []
            }
        }

        guard !newEvents.isEmpty else {
            print("NotificationsManager: no new events after \(lastSeenCreatedAt ?? "nil")")
            return
        }

        // 5. Шлём уведомления (можно только последнее, можно все — я оставляю все)
        for event in newEvents {
            print("NotificationsManager: sending notification for event \(event.id) (\(event.eventType))")
            sendNotification(for: event)
        }

        // 6. Обновляем "последний виденный" createdAt
        if let latest = sorted.last {
            userDefaults.set(latest.createdAt, forKey: lastSeenKey)
            print("NotificationsManager: updated lastSeenCreatedAt = \(latest.createdAt)")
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
