//
//  FetchEventsOperation.swift
//  App for me
//
//  Created by Alex on 17.12.2025.
//


import Foundation

final class FetchEventsOperation: Operation, @unchecked Sendable {
    override func main() {
        if isCancelled { return }

        print("🧩 FetchEventsOperation: started")

        let semaphore = DispatchSemaphore(value: 0)

        Task {
            do {
                let events = try await SupabaseClient.shared.fetchEvents(limit: 100)
                let deviceId = UserDefaults.standard.string(forKey: "deviceId")
                print("🧩 FetchEventsOperation: fetched \(events.count) events, myDeviceId = \(deviceId ?? "nil")")

                NotificationsManager.shared.handleNewEvents(
                    events,
                    trackedDeviceId: deviceId
                )
            } catch {
                print("❌ FetchEventsOperation error: \(error)")
            }
            semaphore.signal()
        }

        semaphore.wait()
        print("🧩 FetchEventsOperation: finished")
    }
}
