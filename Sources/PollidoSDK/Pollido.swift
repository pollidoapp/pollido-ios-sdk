import Foundation

/// Pollido iOS SDK'nın giriş noktası.
///
/// ```swift
/// // Uygulama açılışında bir kez (ör. AppDelegate / App init):
/// Pollido.start(sdkKey: "pk_live_...", apiBase: URL(string: "https://api.ornek.com")!)
///
/// Pollido.identify("musteri-123")          // kullanıcı giriş yapınca
/// Pollido.screen("Sepet")                   // her ekran açıldığında
/// Pollido.track("Add To Cart", properties: ["sku": "X1", "price": 249.9])
/// Pollido.purchase(orderId: "12345")        // satış tamamlanınca
/// Pollido.reset()                           // kullanıcı çıkış yapınca
/// ```
///
/// Tüm çağrılar herhangi bir thread'den yapılabilir; SDK işi kendi kuyruğunda yapar.
/// Popup'lar ana thread'de, uygulamanın üstünde gösterilir.
public enum Pollido {
    /// SDK sürümü (backend'e `sdkVersion` olarak gönderilir).
    public static let sdkVersion = "1.0.0"

    /// Popup linklerini uygulamanın kendisi yönetmek isterse (isteğe bağlı).
    public static var delegate: PollidoDelegate? {
        get { PollidoCore.shared.delegate }
        set { PollidoCore.shared.delegate = newValue }
    }

    /// Geliştirme sırasında konsola ayrıntılı log yazdırır. Varsayılan: kapalı.
    public static var debugLogging: Bool {
        get { Log.enabled }
        set { Log.enabled = newValue }
    }

    /// SDK'yı başlatır. Uygulama açılışında bir kez çağrılmalıdır.
    /// - Parameters:
    ///   - sdkKey: Panelden alınan public anahtar (`pk_test_...` veya `pk_live_...`). Secret anahtar (`sk_`) KULLANMAYIN.
    ///   - apiBase: Pollido API adresi (ör. `https://api.ornek.com`).
    public static func start(sdkKey: String, apiBase: URL) {
        PollidoCore.shared.start(sdkKey: sdkKey, apiBase: apiBase)
    }

    /// Uygulamanın kendi kullanıcı numarasını bağlar. E-posta veya telefon değil,
    /// uygulamanızdaki iç kullanıcı numarasını gönderin. Cihazda saklanır; `reset()` ile silinir.
    public static func identify(_ userId: String) {
        PollidoCore.shared.identify(userId)
    }

    /// Kullanıcı çıkış yaptığında çağrılır: kullanıcı numarası unutulur.
    /// Cihazın anonim kimliği korunur (gösterim sınırları sıfırlanmasın diye).
    public static func reset() {
        PollidoCore.shared.reset()
    }

    /// Bir ekranın açıldığını bildirir. Paneldeki "ekran" tetikleyicili popup'lar bununla açılır.
    /// iOS ve Android uygulamanızda aynı ekran için AYNI adı kullanın.
    public static func screen(_ name: String, properties: [String: Any] = [:]) {
        PollidoCore.shared.screen(name, properties: properties)
    }

    /// Özel bir olay gönderir (kitle hedeflemede kullanılır).
    /// Özellikler düz olmalıdır: metin, sayı, Bool. Liste ve iç içe sözlük gönderilmez.
    public static func track(_ name: String, properties: [String: Any] = [:]) {
        PollidoCore.shared.track(name, properties: properties)
    }

    /// Satışı bildirir. Satış, kullanıcının son günlerde gördüğü kampanyalara yazılır.
    /// `orderId` gönderilirse aynı sipariş iki kez sayılmaz.
    public static func purchase(orderId: String? = nil, properties: [String: Any] = [:]) {
        PollidoCore.shared.purchase(orderId: orderId, properties: properties)
    }

    /// Açık popup'ı kapatır (ör. uygulama kendi akışında gerekiyorsa).
    public static func closePopup() {
        PollidoCore.shared.closePopup()
    }

    /// Bu cihazın anonim kimliği (destek ve test için).
    public static var anonymousId: String? {
        PollidoCore.shared.currentAnonymousId
    }
}

/// Popup butonundaki hangi aksiyon için link açılıyor.
public enum PollidoLinkAction: String {
    /// Ana buton (kampanyanın buton linki)
    case click
    /// Kapatma butonu (kampanyanın kapatma linki)
    case close
}

/// Popup linklerini uygulamanın yönetmesi için (isteğe bağlı).
public protocol PollidoDelegate: AnyObject {
    /// Popup'tan güvenli bir link açılmak üzere. `true` dönerseniz SDK linki açar;
    /// `false` dönerseniz açmaz (ör. uygulama içi yönlendirmeyi kendiniz yaparsınız).
    /// Tehlikeli linkler (`javascript:` vb.) bu metoda hiç gelmez.
    func pollido(shouldOpen url: URL, action: PollidoLinkAction) -> Bool
}

public extension PollidoDelegate {
    func pollido(shouldOpen url: URL, action: PollidoLinkAction) -> Bool { true }
}
