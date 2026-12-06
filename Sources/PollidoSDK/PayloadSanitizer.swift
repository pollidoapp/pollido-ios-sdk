import Foundation

/// JSON'a yazılabilir düz değer (backend yalnızca bunları kabul eder).
enum JSONValue: Encodable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

/// Gönderilecek veriyi backend'in kurallarına uydurur (backend: utils/sdkPayload.js).
/// Amaç: SDK hiçbir zaman `400 INVALID_SDK_PAYLOAD` almasın. Kurala uymayan özellikler
/// atılır ve uyarı yazılır; uzun metinler kısaltılır (backend de böyle yapar).
enum PayloadSanitizer {
    static let systemEvents: Set<String> = ["$page_view", "$screen_view", "$purchase"]
    static let maxEventNameLength = 64
    static let maxProperties = 30
    static let maxKeyLength = 40
    static let maxStringLength = 500
    static let maxURLLength = 2048
    static let maxUserIdLength = 128
    static let urlKeys: Set<String> = ["url", "path", "referrer"]

    /// Geçerli olay adı ya da nil. `$` ile başlayan adlar yalnızca SDK'nın kendi olayları için.
    static func eventName(_ raw: String, allowSystem: Bool) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            Log.warn("Olay adı boş olamaz")
            return nil
        }
        guard name.count <= maxEventNameLength else {
            Log.warn("Olay adı en fazla \(maxEventNameLength) karakter olabilir: \(name.prefix(20))…")
            return nil
        }
        guard !containsControlCharacters(name) else {
            Log.warn("Olay adı geçersiz karakter içeriyor")
            return nil
        }
        if name.hasPrefix("$") && !(allowSystem && systemEvents.contains(name)) {
            Log.warn("\"$\" ile başlayan olay adları sisteme ayrılmıştır: \(name)")
            return nil
        }
        return name
    }

    /// Kullanıcı numarası: en fazla 128 karakter, kontrol karakteri yok.
    static func userId(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= maxUserIdLength, !containsControlCharacters(value) else {
            Log.warn("identify: kullanıcı numarası geçersiz (boş, \(maxUserIdLength) karakterden uzun veya kontrol karakteri içeriyor)")
            return nil
        }
        return value
    }

    static func properties(_ raw: [String: Any]) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for key in raw.keys.sorted() {
            guard isValidKey(key) else {
                Log.warn("Geçersiz özellik adı atlandı: \"\(key.prefix(50))\" (en fazla \(maxKeyLength) karakter; harf, rakam, \"-\" ve \"_\")")
                continue
            }
            guard let value = jsonValue(raw[key] as Any, key: key) else {
                Log.warn("\"\(key)\" atlandı: yalnızca metin, sayı, Bool veya NSNull gönderilebilir (liste ve iç içe sözlük desteklenmez)")
                continue
            }
            guard result.count < maxProperties else {
                Log.warn("Bir olayda en fazla \(maxProperties) özellik gönderilebilir; fazlası atlandı")
                break
            }
            result[key] = value
        }
        return result
    }

    static func isValidKey(_ key: String) -> Bool {
        guard !key.isEmpty, key.count <= maxKeyLength else { return false }
        return key.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
        }
    }

    private static func jsonValue(_ value: Any, key: String) -> JSONValue? {
        if value is NSNull { return .null }
        // Sayılar ve Bool: Swift bunları NSNumber'a köprüler ve "as? Bool" 1/0 sayısını da
        // Bool sanar. Bu yüzden NSNumber'ın gerçek iç tipine bakılır.
        if !(value is String), let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            let kind = String(cString: number.objCType)
            if kind == "d" || kind == "f" {
                let double = number.doubleValue
                return double.isFinite ? .double(double) : nil
            }
            if kind == "Q" || kind == "L" || kind == "I" { // işaretsiz tamsayılar
                return number.uint64Value <= UInt64(Int.max) ? .int(number.intValue) : nil
            }
            return .int(number.intValue)
        }
        switch value {
        case let v as String:
            let max = urlKeys.contains(key) ? maxURLLength : maxStringLength
            return .string(v.count > max ? String(v.prefix(max)) : v)
        case let v as URL:
            return .string(String(v.absoluteString.prefix(maxURLLength)))
        default:
            return nil
        }
    }

    private static func containsControlCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f }
    }
}
