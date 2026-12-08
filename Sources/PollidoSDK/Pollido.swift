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
    public static let sdkVersion = "1.1.0"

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

    // MARK: - Push bildirimleri

    /// Kullanıcıdan bildirim izni ister. İzin verilirse cihazı Apple'a kaydeder; Apple'ın verdiği
    /// anahtar `AppDelegate`'teki `didRegisterForRemoteNotificationsWithDeviceToken` metoduna gelir,
    /// orada `Pollido.setPushToken(deviceToken)` çağırın.
    /// İzni kendi akışınızda istiyorsanız bu metodu kullanmanız gerekmez.
    public static func registerForPushNotifications(completion: ((Bool) -> Void)? = nil) {
        PushPermission.request(completion: completion)
    }

    /// Apple'ın verdiği cihaz anahtarını Pollido'ya kaydeder. Her açılışta çağrılabilir;
    /// kullanıcı numarası (`identify`) değişince anahtar otomatik güncellenir.
    public static func setPushToken(_ deviceToken: Data) {
        PollidoCore.shared.setPushToken(deviceToken)
    }

    /// Bu cihaza Pollido'dan bildirim gönderilmesini durdurur (ör. kullanıcı uygulama içinden
    /// bildirimleri kapattı). Tekrar açmak için `setPushToken` çağırın.
    public static func removePushToken() {
        PollidoCore.shared.removePushToken()
    }

    /// Kullanıcı bir bildirime dokunduğunda çağırın (`userNotificationCenter(_:didReceive:...)`).
    /// Bildirim Pollido'dan geldiyse açılmayı bildirir, bildirimdeki linki açar ve `true` döner.
    /// Başka bir kaynaktan geldiyse hiçbir şey yapmaz ve `false` döner.
    @discardableResult
    public static func handleNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        PollidoCore.shared.handleNotification(userInfo)
    }

    /// Uygulamanız bir adresle açıldığında çağırın (SwiftUI: `.onOpenURL`, UIKit: `scene(_:openURLContexts:)`
    /// veya `application(_:open:options:)`). Panelde "Test cihazı ekle" QR kodu okutulunca bu telefonu
    /// test cihazı yapar ve `true` döner. Pollido'ya ait olmayan adreslerde hiçbir şey yapmaz, `false` döner.
    @discardableResult
    public static func handleURL(_ url: URL) -> Bool {
        PollidoCore.shared.handleURL(url)
    }

    /// Bildirim Pollido'dan mı geldi.
    public static func isPollidoNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        PollidoCore.pollidoInfo(userInfo) != nil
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
    /// Push bildirimine dokunuldu (bildirimin linki)
    case push
}

/// Popup linklerini uygulamanın yönetmesi için (isteğe bağlı).
public protocol PollidoDelegate: AnyObject {
    /// Popup'tan veya push bildiriminden güvenli bir link açılmak üzere. `true` dönerseniz SDK linki açar;
    /// `false` dönerseniz açmaz (ör. uygulama içi yönlendirmeyi kendiniz yaparsınız).
    /// Tehlikeli linkler (`javascript:` vb.) bu metoda hiç gelmez.
    func pollido(shouldOpen url: URL, action: PollidoLinkAction) -> Bool
}

public extension PollidoDelegate {
    func pollido(shouldOpen url: URL, action: PollidoLinkAction) -> Bool { true }
}
