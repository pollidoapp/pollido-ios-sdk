import Foundation

/// Cihazın anonim kimliği ve (varsa) uygulamanın kullanıcı numarası.
///
/// - Anonim kimlik `ios_<uuid>` biçimindedir ve `UserDefaults`'ta saklanır. Uygulama silinince
///   kimlik de silinir (KVKK açısından istenen davranış; Keychain bilerek kullanılmaz).
/// - Kullanıcı numarası `identify` ile verilir, `reset` ile silinir.
final class Identity {
    static let anonymousIdKey = "pollido_anonymous_id"
    static let userIdKey = "pollido_user_id"

    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var anonymousId: String {
        lock.lock()
        defer { lock.unlock() }
        if let existing = defaults.string(forKey: Identity.anonymousIdKey), Identity.isValidId(existing) {
            return existing
        }
        let fresh = "ios_" + UUID().uuidString.lowercased()
        defaults.set(fresh, forKey: Identity.anonymousIdKey)
        return fresh
    }

    var userId: String? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return defaults.string(forKey: Identity.userIdKey)
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            if let value = newValue {
                defaults.set(value, forKey: Identity.userIdKey)
            } else {
                defaults.removeObject(forKey: Identity.userIdKey)
            }
        }
    }

    /// Backend kuralı (utils/sdkPayload.js): en fazla 64 karakter; harf, rakam, "-" ve "_".
    static func isValidId(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 64 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII || scalar == "-" || scalar == "_"
        }
    }
}
