import Foundation

/// Test cihazı QR kodu okutulunca telefonda gösterilen kısa uyarı.
/// Telefonun dili Türkçe ise Türkçe, değilse İngilizce.
struct TestDeviceNotice: Equatable {
    let title: String
    let message: String
    let button: String

    static var phoneIsTurkish: Bool {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") ?? false
    }

    static func added(name: String?, turkish: Bool) -> TestDeviceNotice {
        if turkish {
            return TestDeviceNotice(
                title: "Test cihazı eklendi",
                message: "\(name ?? "Bu telefon") artık test bildirimlerini alabilir.",
                button: "Tamam"
            )
        }
        return TestDeviceNotice(
            title: "Test device added",
            message: "\(name ?? "This phone") can now receive test notifications.",
            button: "OK"
        )
    }

    /// - Parameter codeRejected: sunucu kodu kabul etmedi (süresi dolmuş veya kullanılmış)
    static func failed(codeRejected: Bool, turkish: Bool) -> TestDeviceNotice {
        if turkish {
            return TestDeviceNotice(
                title: "Test cihazı eklenemedi",
                message: codeRejected
                    ? "Kodun süresi dolmuş veya kod daha önce kullanılmış. Panelden yeni kod alın."
                    : "İnternet bağlantınızı kontrol edip kodu tekrar okutun.",
                button: "Tamam"
            )
        }
        return TestDeviceNotice(
            title: "Could not add test device",
            message: codeRejected
                ? "The code has expired or was already used. Get a new code from the panel."
                : "Check your internet connection and scan the code again.",
            button: "OK"
        )
    }
}
