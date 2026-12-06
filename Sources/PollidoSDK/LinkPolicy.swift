import Foundation

/// Popup butonundaki bir linkle ne yapılacağı.
enum LinkDecision: Equatable {
    /// Güvenli: aç (uygulama delegate'i reddetmezse)
    case open(URL)
    /// Hiçbir şey açma, sadece popup'ı kapat (boş link, `app://cancel`, site içi yol)
    case dismissOnly
    /// Tehlikeli veya geçersiz: asla açma
    case blocked(String)
}

/// Popup linklerinin güvenlik kuralı (backend: utils/popupLink.js, mobil kuralı).
///   - `javascript:`, `data:`, `vbscript:`, `file:`, `blob:` asla açılmaz
///   - `https://` ve `http://` (alan adı olan) açılır
///   - uygulama linkleri (`myapp://urun/5`) açılır
///   - `app://cancel` (kapatma linkinin varsayılanı) yalnızca kapatır
///   - `/sepet` gibi site içi yolların uygulamada anlamı yok: yalnızca kapatır
enum LinkPolicy {
    static let blockedSchemes: Set<String> = ["javascript", "data", "vbscript", "file", "blob"]
    static let cancelLink = "app://cancel"

    static func decide(_ raw: String?) -> LinkDecision {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return .dismissOnly
        }

        // Tarayıcılar ve sistem linkteki boşluk/kontrol karakterlerini yok sayabilir
        // ("java\tscript:"). Şema bunlar temizlenmiş haliyle okunur.
        let cleaned = String(String.UnicodeScalarView(trimmed.unicodeScalars.filter { $0.value > 0x20 && $0.value != 0x7f }))
        let scheme = schemeOf(cleaned)

        if let scheme = scheme, blockedSchemes.contains(scheme) {
            return .blocked("\"\(scheme):\" linkleri güvenlik nedeniyle açılmaz")
        }
        if cleaned.lowercased() == cancelLink {
            return .dismissOnly
        }
        guard let scheme = scheme else {
            return .dismissOnly // site içi yol (/sepet): uygulamada karşılığı yok
        }
        guard cleaned == trimmed, let url = URL(string: trimmed) else {
            return .blocked("Geçersiz link")
        }
        if scheme == "http" || scheme == "https" {
            guard let host = url.host, !host.isEmpty else { return .blocked("Geçersiz web adresi") }
        }
        return .open(url)
    }

    private static func schemeOf(_ value: String) -> String? {
        guard let colon = value.firstIndex(of: ":") else { return nil }
        let candidate = value[..<colon]
        guard let first = candidate.unicodeScalars.first, first.isASCII, CharacterSet.letters.contains(first) else {
            return nil
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "+.-"))
        guard candidate.unicodeScalars.allSatisfy({ $0.isASCII && allowed.contains($0) }) else { return nil }
        return candidate.lowercased()
    }
}
