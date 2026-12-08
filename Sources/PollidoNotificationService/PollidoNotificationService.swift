// Pollido bildirim eklentisi (Notification Service Extension)
//
// iPhone, bildirimdeki görseli kendisi indirmez. Görselli bir Pollido bildirimi gelince
// (sunucu "mutable-content": 1 gönderir) iOS bildirimi göstermeden önce bu eklentiyi çalıştırır;
// eklenti görseli indirir ve bildirime ekler. Görsel inmezse bildirim görselsiz gösterilir,
// hiçbir zaman kaybolmaz.
//
// Kurulum (müşteri uygulaması):
//   1. Xcode → File → New → Target → Notification Service Extension
//   2. Eklenti hedefine "PollidoNotificationService" kitaplığını ekleyin
//   3. Oluşan NotificationService.swift dosyasının içeriğini şununla değiştirin:
//        import PollidoNotificationService
//        class NotificationService: PollidoNotificationService {}
//
// Kendi eklentiniz zaten varsa sınıfınızı değiştirmeden `PollidoRichPush.handle` kullanın.
// Bu kitaplık ana SDK'ya bağlı değildir: eklentinin bellek sınırı düşüktür, yalnızca gereken kod gelir.

import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Görsel indirme kuralları (eklenti dışında da test edilebilsin diye ayrı)
public enum PollidoRichPush {
    /// Apple'ın görsel eki sınırı 10 MB
    static let maxImageBytes = 10 * 1024 * 1024
    /// Eklentiye ~30 sn verilir; indirme bundan önce bitmeli
    static let timeout: TimeInterval = 20

    /// Bildirimdeki Pollido görsel adresi. Yalnızca https kabul edilir.
    public static func imageURL(from userInfo: [AnyHashable: Any]) -> URL? {
        guard let pollido = userInfo["pollido"] as? [String: Any],
              let raw = pollido["image"] as? String,
              raw.count <= 2048,
              let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false
        else { return nil }
        return url
    }

    /// İndirilen içeriğin türüne göre dosya uzantısı (iOS eki uzantıdan tanır).
    /// Desteklenmeyen tür → nil (ek yapılmaz, bildirim görselsiz gösterilir).
    static func fileExtension(mimeType: String?, url: URL) -> String? {
        switch mimeType?.lowercased().split(separator: ";").first.map({ $0.trimmingCharacters(in: .whitespaces) }) {
        case "image/jpeg", "image/jpg": return "jpg"
        case "image/png": return "png"
        case "image/gif": return "gif"
        case "image/heic": return "heic"
        case nil, "application/octet-stream", "binary/octet-stream":
            // Sunucu türü bildirmediyse adresin uzantısına bak
            let ext = url.pathExtension.lowercased()
            return ["jpg", "jpeg", "png", "gif", "heic"].contains(ext) ? (ext == "jpeg" ? "jpg" : ext) : nil
        default:
            return nil // ör. text/html: hata sayfası, görsel değil
        }
    }

    #if canImport(UserNotifications) && !os(watchOS)
    /// Kendi bildirim eklentiniz varsa didReceive içinden çağırın.
    /// Pollido bildirimi değilse (görsel yoksa) false döner ve hiçbir şey yapmaz; bildirimi siz tamamlarsınız.
    /// true dönerse contentHandler Pollido tarafından (görselli ya da görselsiz) mutlaka çağrılır.
    @discardableResult
    public static func handle(
        _ request: UNNotificationRequest,
        contentHandler: @escaping (UNNotificationContent) -> Void
    ) -> Bool {
        guard let url = imageURL(from: request.content.userInfo),
              let content = request.content.mutableCopy() as? UNMutableNotificationContent
        else { return false }
        download(url) { attachment in
            if let attachment { content.attachments = [attachment] }
            contentHandler(content)
        }
        return true
    }

    static func download(_ url: URL, completion: @escaping (UNNotificationAttachment?) -> Void) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config)
        let task = session.downloadTask(with: url) { tempURL, response, _ in
            defer { session.finishTasksAndInvalidate() }
            guard let tempURL,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let ext = fileExtension(mimeType: http.mimeType, url: url),
                  let size = (try? FileManager.default.attributesOfItem(atPath: tempURL.path))?[.size] as? Int,
                  size > 0, size <= maxImageBytes
            else { return completion(nil) }
            // iOS eki doğru uzantılı, kalıcı bir dosyadan okur
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pollido-push", isDirectory: true)
            let file = dir.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: tempURL, to: file)
                completion(try UNNotificationAttachment(identifier: "pollido-image", url: file))
            } catch {
                completion(nil)
            }
        }
        task.resume()
    }
    #endif
}

#if canImport(UserNotifications) && !os(watchOS)
/// Hazır bildirim eklentisi: `class NotificationService: PollidoNotificationService {}` yeterli.
/// Pollido dışındaki bildirimler olduğu gibi gösterilir.
open class PollidoNotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var original: UNNotificationContent?
    private let lock = NSLock()

    open override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        lock.lock()
        self.contentHandler = contentHandler
        original = request.content
        lock.unlock()
        let handled = PollidoRichPush.handle(request) { [weak self] content in
            self?.finish(with: content)
        }
        if !handled { finish(with: request.content) }
    }

    /// Süre dolmak üzere: görsel inmediyse bildirimi görselsiz göster
    open override func serviceExtensionTimeWillExpire() {
        lock.lock()
        let content = original
        lock.unlock()
        if let content { finish(with: content) }
    }

    /// contentHandler yalnızca bir kez çağrılır
    private func finish(with content: UNNotificationContent) {
        lock.lock()
        let handler = contentHandler
        contentHandler = nil
        lock.unlock()
        handler?(content)
    }
}
#endif
