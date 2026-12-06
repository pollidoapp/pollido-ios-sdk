import Foundation

/// SDK logları. Uyarılar her zaman, ayrıntılar yalnızca `Pollido.debugLogging = true` iken yazılır.
enum Log {
    static var enabled = false

    static func debug(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        print("[Pollido] \(message())")
    }

    static func warn(_ message: String) {
        print("[Pollido] ⚠️ \(message)")
    }
}
