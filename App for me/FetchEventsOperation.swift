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
                let trackedDeviceId = UserDefaults.standard.string(forKey: "trackedDeviceId")
                print("🧩 FetchEventsOperation: fetched \(events.count) events, trackedId = \(trackedDeviceId ?? "nil")")

                NotificationsManager.shared.handleNewEvents(
                    events,
                    trackedDeviceId: trackedDeviceId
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
