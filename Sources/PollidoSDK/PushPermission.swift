import Foundation
#if os(iOS)
import UIKit
import UserNotifications
#endif

/// Bildirim izni isteme ve cihazı Apple'a kaydetme (yalnızca iOS).
enum PushPermission {
    static func request(completion: ((Bool) -> Void)?) {
        #if os(iOS)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error { Log.warn("Bildirim izni istenemedi: \(error.localizedDescription)") }
            DispatchQueue.main.async {
                if granted { UIApplication.shared.registerForRemoteNotifications() }
                completion?(granted)
            }
        }
        #else
        completion?(false)
        #endif
    }
}
