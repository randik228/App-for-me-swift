import Foundation

class FetchEventsOperation: Operation {
    override func main() {
        if isCancelled { return }

        let semaphore = DispatchSemaphore(value: 0)

        Task {
            do {
                let events = try await SupabaseClient.shared.fetchEvents(limit: 100)
                let trackedDeviceId = UserDefaults.standard.string(forKey: "tracked_device_id")

                NotificationsManager.shared.handleNewEvents(
                    events,
                    trackedDeviceId: trackedDeviceId
                )
            } catch {
                print("Background fetch events failed: \(error)")
            }
            semaphore.signal()
        }

        semaphore.wait()
    }
}