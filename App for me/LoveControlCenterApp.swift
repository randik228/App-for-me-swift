import SwiftUI

@main
struct LoveControlCenterApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var eventsViewModel = EventsViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    NotificationsManager.shared.requestAuthorization()
                }
                .environmentObject(eventsViewModel)
        }
    }
}
