import UIKit
import BackgroundTasks
import UserNotifications
import Supabase

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil
    ) -> Bool {

        print("🔵 AppDelegate didFinishLaunching")

        // делегат уведомлений
        UNUserNotificationCenter.current().delegate = self

        // регистрируем BGTask
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "com.randik.App-for-me.fetchEvents",
            using: nil
        ) { task in
            print("🟡 BGTaskScheduler: handleAppRefresh called")
            self.handleAppRefresh(task: task as! BGAppRefreshTask)
        }

        // на всякий случай сразу планируем первую задачу
        scheduleAppRefresh()

        // Анонимная авторизация в Supabase SDK
        // ВАЖНО: проверяем сессию перед signInAnonymously
        // Если уже есть не-анонимная сессия (recovery или email login) — не перебиваем её
        Task {
            do {
                let current = try? await SupabaseClient.shared.client.auth.session
                let hasRealSession = current != nil && !(current?.user.isAnonymous ?? true)
                if hasRealSession {
                    print("ℹ️ AppDelegate: уже есть реальная сессия, пропускаем signInAnonymously")
                    return
                }
                try await SupabaseClient.shared.client.auth.signInAnonymously()
                print("🟢 Supabase anonymous sign-in OK")
            } catch {
                print("❌ Supabase anonymous sign-in failed:", error)
            }
        }

        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        print("🔵 applicationDidEnterBackground → scheduleAppRefresh()")
        scheduleAppRefresh()
    }

    private func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(
            identifier: "com.randik.App-for-me.fetchEvents"
        )
        // просим не раньше чем через 15 минут
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)

        do {
            try BGTaskScheduler.shared.submit(request)
            print("🟢 BGTaskScheduler: refresh task submitted")
        } catch {
            print("❌ Could not schedule app refresh: \(error)")
        }
    }

    private func handleAppRefresh(task: BGAppRefreshTask) {
        print("🟡 handleAppRefresh START")

        // планируем следующую задачу
        scheduleAppRefresh()

        let queue = OperationQueue()
        let operation = FetchEventsOperation()

        task.expirationHandler = {
            print("⚠️ BG task expired")
            queue.cancelAllOperations()
        }

        operation.completionBlock = {
            let success = !operation.isCancelled
            print("🟡 handleAppRefresh END, success = \(success)")
            task.setTaskCompleted(success: success)
        }

        queue.addOperation(operation)
    }

    // показываем уведомления даже когда приложение активно
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
}

