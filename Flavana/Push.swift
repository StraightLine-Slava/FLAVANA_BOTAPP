import SwiftUI
import UIKit
import UserNotifications

/// Пуш-уведомления от самого приложения (Apple Push Notification service).
/// Токен телефона сохраняется в Supabase (таблица devices), а функция flavana-push
/// отправляет уведомление второму человеку при каждом сигнале, ответе, статусе и сообщении.
@MainActor
final class PushCenter: ObservableObject {
    static let shared = PushCenter()

    @Published var token: String?
    @Published var openChat = false
    @Published var authorized = false
    /// Открыт ли сейчас чат — тогда баннер о новом сообщении не нужен.
    var chatVisible = false

    #if DEBUG
    let environment = "sandbox"
    #else
    let environment = "production"
    #endif

    func requestAuthorization() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        authorized = granted
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    func clearBadge() {
        UNUserNotificationCenter.current().setBadgeCount(0)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in PushCenter.shared.token = hex }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("APNs registration failed:", error.localizedDescription)
    }

    // Уведомление пришло, когда приложение открыто
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let thread = notification.request.content.userInfo["thread"] as? String
        let chatOpen = await MainActor.run { PushCenter.shared.chatVisible }
        if thread == "chat" && chatOpen { return [] }
        return [.banner, .sound, .list]
    }

    // Нажали на уведомление
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let thread = response.notification.request.content.userInfo["thread"] as? String
        await MainActor.run {
            if thread == "chat" { PushCenter.shared.openChat = true }
        }
    }
}
