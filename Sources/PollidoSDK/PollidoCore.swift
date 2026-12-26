import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Popup'ı ekranda gösteren katman (iOS'ta WKWebView; testlerde sahte gösterici).
protocol PopupPresenting: AnyObject {
    var isShowing: Bool { get }
    /// - onLoad: popup içeriği yüklenip göründüğünde (gösterim bildirimi için) bir kez
    /// - onAction: kullanıcı butona veya kapatmaya bastığında (aksiyon, link)
    func show(html: String, onLoad: @escaping () -> Void, onAction: @escaping (PollidoLinkAction, String?) -> Void)
    func dismiss()
}

/// SDK'nın asıl işi burada: kimlik, olay gönderme, popup gösterme, etkileşim bildirme.
/// Durum `queue` üzerinde tutulur; popup ve link açma ana thread'de yapılır.
final class PollidoCore {
    static let shared = PollidoCore()

    weak var delegate: PollidoDelegate?

    private let queue = DispatchQueue(label: "com.pollido.sdk")
    private let identity: Identity
    private let session: URLSession
    private let makePresenter: () -> PopupPresenting?
    private let openURL: (URL) -> Void

    private var client: APIClient?
    private var presenter: PopupPresenting?
    /// Apple'ın verdiği cihaz anahtarı (hex). Yalnızca bellekte: uygulama her açılışta yeniden alır.
    private var pushToken: String?
    /// start'tan önce dokunulan bildirimler (başlatılınca bildirilir)
    private var pendingOpens: [String] = []
    /// start'tan önce okutulan test cihazı kodu
    private var pendingTestCode: String?
    private let notify: (TestDeviceNotice) -> Void
    /// Uygulamanın adres şeması (Info.plist > URL Types). Test cihazı QR kodu için panele bildirilir.
    private let appURLScheme: String?

    init(identity: Identity = Identity(),
         session: URLSession = .shared,
         makePresenter: @escaping () -> PopupPresenting? = PollidoCore.defaultPresenter,
         openURL: @escaping (URL) -> Void = PollidoCore.defaultOpenURL,
         notify: @escaping (TestDeviceNotice) -> Void = PollidoCore.defaultNotify,
         appURLScheme: String? = PollidoCore.urlScheme(in: Bundle.main.infoDictionary)) {
        self.identity = identity
        self.session = session
        self.makePresenter = makePresenter
        self.openURL = openURL
        self.notify = notify
        self.appURLScheme = appURLScheme
    }

    var currentAnonymousId: String? { identity.anonymousId }

    // MARK: - Herkese açık API'nin karşılıkları

    func start(sdkKey: String, apiBase: URL) {
        let key = sdkKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix("pk_") else {
            if key.hasPrefix("sk_") {
                Log.warn("start: secret anahtar (sk_) uygulamaya KONULMAMALI. Panelden public anahtar (pk_) alın.")
            } else {
                Log.warn("start: geçersiz SDK anahtarı. Panelden alınan public anahtarı (pk_test_... / pk_live_...) kullanın.")
            }
            return
        }
        guard let scheme = apiBase.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            Log.warn("start: apiBase bir web adresi olmalı (https://...)")
            return
        }
        queue.async {
            self.client = APIClient(baseURL: apiBase, sdkKey: key, session: self.session)
            Log.debug("Başlatıldı. Anonim kimlik: \(self.identity.anonymousId)")
            self.syncPushToken()
            let opens = self.pendingOpens
            self.pendingOpens = []
            opens.forEach { self.reportOpened($0) }
            if let code = self.pendingTestCode {
                self.pendingTestCode = nil
                self.pairTestDevice(code)
            }
        }
    }

    func identify(_ userId: String) {
        guard let value = PayloadSanitizer.userId(userId) else { return }
        queue.async {
            guard self.identity.userId != value else { return }
            self.identity.userId = value
            self.syncPushToken() // bildirimler bu kullanıcıya gitsin
        }
    }

    func reset() {
        queue.async {
            self.identity.userId = nil
            self.syncPushToken() // çıkış yapan kullanıcıya bildirim gitmesin
        }
        Log.debug("Kullanıcı numarası silindi (reset)")
    }

    // MARK: - Push

    func setPushToken(_ deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        guard !hex.isEmpty else {
            Log.warn("setPushToken: boş cihaz anahtarı")
            return
        }
        queue.async {
            self.pushToken = hex
            self.syncPushToken()
        }
    }

    func removePushToken() {
        queue.async {
            self.pushToken = nil
            guard let client = self.client else { return }
            client.removePushToken(PushRemoveBody(anonymousId: self.identity.anonymousId)) { result in
                if case .failure(let error) = result { Log.warn("Bildirim anahtarı silinemedi: \(error)") }
            }
            Log.debug("Bildirim anahtarı silindi")
        }
    }

    /// Bildirim Pollido'dan mı geldi (içinde "pollido" alanı var mı)
    static func pollidoInfo(_ userInfo: [AnyHashable: Any]) -> [String: Any]? {
        guard let info = userInfo["pollido"] as? [String: Any], info["pushId"] is String else { return nil }
        return info
    }

    /// Kullanıcı bildirime dokundu: açılmayı bildir, varsa linki aç. Pollido bildirimi değilse false.
    func handleNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        guard let info = PollidoCore.pollidoInfo(userInfo), let pushId = info["pushId"] as? String else {
            return false
        }
        queue.async {
            if self.client == nil {
                self.pendingOpens.append(pushId)
            } else {
                self.reportOpened(pushId)
            }
        }
        if let link = info["link"] as? String {
            DispatchQueue.main.async { self.handleLink(link, action: .push) }
        }
        return true
    }

    // MARK: - Test cihazı (panelde QR kod)

    /// Info.plist'teki URL Types içinden uygulamanın kendi adres şeması. Giriş sağlayıcılarının
    /// (Facebook "fb123…", Google "com.googleusercontent…") şemaları atlanır.
    static func urlScheme(in info: [String: Any]?) -> String? {
        guard let types = info?["CFBundleURLTypes"] as? [[String: Any]] else { return nil }
        let schemes = types.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }
        return schemes
            .map { $0.lowercased() }
            .first { scheme in
                scheme.range(of: "^[a-z][a-z0-9+.-]{1,39}$", options: .regularExpression) != nil
                    && !["http", "https"].contains(scheme)
                    && scheme.range(of: "^fb[0-9]+", options: .regularExpression) == nil
                    && !scheme.contains("googleusercontent")
            }
    }

    /// Panelin QR kodu "<şema>://pollido/test-device?code=KOD" adresini taşır.
    /// Bu adres değilse false döner (uygulama kendi linklerini işlemeye devam eder).
    static func testDeviceCode(from url: URL) -> String? {
        guard url.host?.lowercased() == "pollido", url.path == "/test-device",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let code = items.first(where: { $0.name == "code" })?.value?.trimmingCharacters(in: .whitespaces),
              (6...12).contains(code.count),
              code.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) && $0.isASCII })
        else { return nil }
        return code.uppercased()
    }

    func handleURL(_ url: URL) -> Bool {
        guard let code = PollidoCore.testDeviceCode(from: url) else { return false }
        queue.async {
            if self.client == nil {
                self.pendingTestCode = code
            } else {
                self.pairTestDevice(code)
            }
        }
        return true
    }

    /// queue üzerinde çağrılır
    private func pairTestDevice(_ code: String) {
        guard let client = client else { return }
        let turkish = TestDeviceNotice.phoneIsTurkish
        client.pairTestDevice(PushTestDeviceBody(anonymousId: identity.anonymousId, code: code)) { [notify] result in
            let notice: TestDeviceNotice
            switch result {
            case .success(let name):
                notice = .added(name: name, turkish: turkish)
                Log.debug("Test cihazı eklendi")
            case .failure(let error):
                var codeRejected = false
                if case .http(400, _) = error { codeRejected = true }
                notice = .failed(codeRejected: codeRejected, turkish: turkish)
                Log.warn("Test cihazı eklenemedi: \(error)")
            }
            DispatchQueue.main.async { notify(notice) }
        }
    }

    /// queue üzerinde çağrılır
    private func reportOpened(_ pushId: String) {
        guard let client = client else { return }
        client.pushOpened(PushOpenedBody(anonymousId: identity.anonymousId, pushId: pushId)) { result in
            if case .failure(let error) = result { Log.warn("Bildirim açılması bildirilemedi: \(error)") }
        }
    }

    /// queue üzerinde çağrılır: bilinen anahtarı güncel kullanıcıyla backend'e gönderir
    private func syncPushToken() {
        guard let token = pushToken, let client = client else { return }
        let body = PushTokenBody(
            anonymousId: identity.anonymousId,
            userId: identity.userId,
            pushToken: token,
            platform: "ios",
            sdkVersion: Pollido.sdkVersion,
            urlScheme: appURLScheme
        )
        client.registerPushToken(body) { result in
            switch result {
            case .success: Log.debug("Bildirim anahtarı kaydedildi")
            case .failure(let error): Log.warn("Bildirim anahtarı kaydedilemedi: \(error)")
            }
        }
    }

    func screen(_ name: String, properties: [String: Any]) {
        let screen = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !screen.isEmpty else {
            Log.warn("screen: ekran adı boş olamaz")
            return
        }
        var props = properties
        props["screen"] = screen
        send(name: "$screen_view", properties: props, allowSystem: true)
    }

    func track(_ name: String, properties: [String: Any]) {
        send(name: name, properties: properties, allowSystem: false)
    }

    func purchase(orderId: String?, properties: [String: Any]) {
        var props = properties
        if let orderId = orderId?.trimmingCharacters(in: .whitespacesAndNewlines), !orderId.isEmpty {
            props["orderId"] = orderId
        }
        send(name: "$purchase", properties: props, allowSystem: true)
    }

    func closePopup() {
        DispatchQueue.main.async { self.presenter?.dismiss() }
    }

    // MARK: - Olay gönderme ve popup

    private func send(name: String, properties: [String: Any], allowSystem: Bool) {
        guard let eventName = PayloadSanitizer.eventName(name, allowSystem: allowSystem) else { return }
        let cleaned = PayloadSanitizer.properties(properties)

        queue.async {
            guard let client = self.client else {
                Log.warn("Önce Pollido.start(...) çağırın. Olay gönderilmedi: \(eventName)")
                return
            }
            let body = EvaluateBody(
                anonymousId: self.identity.anonymousId,
                userId: self.identity.userId,
                platform: "ios",
                sdkVersion: Pollido.sdkVersion,
                event: EventBody(name: eventName, properties: cleaned)
            )
            Log.debug("Olay gönderiliyor: \(eventName)")
            client.evaluate(body) { result in
                switch result {
                case .failure(let error):
                    Log.warn("Olay gönderilemedi (\(eventName)): \(error)")
                case .success(let campaigns):
                    guard let campaign = campaigns.first else { return }
                    DispatchQueue.main.async { self.present(campaign, client: client) }
                }
            }
        }
    }

    /// Ana thread'de çağrılır. Aynı anda tek popup: açık olan varsa yenisi gösterilmez.
    private func present(_ campaign: Campaign, client: APIClient) {
        if presenter == nil { presenter = makePresenter() }
        guard let presenter = presenter else {
            Log.debug("Bu platformda popup gösterilemez")
            return
        }
        guard !presenter.isShowing else {
            Log.debug("Açık bir popup var; yenisi gösterilmedi")
            return
        }

        let report: (InteractionType) -> Void = { [weak self] type in
            guard let self = self else { return }
            self.queue.async {
                let body = InteractionBody(
                    anonymousId: self.identity.anonymousId,
                    userId: self.identity.userId,
                    experienceId: campaign.experienceId
                )
                client.interaction(type, campaignId: campaign.id, body: body) { result in
                    if case .failure(let error) = result {
                        Log.warn("\(type.rawValue) bildirilemedi: \(error)")
                    }
                }
            }
        }

        presenter.show(
            html: campaign.html,
            onLoad: { report(.impression) },
            onAction: { [weak self] action, link in
                report(action == .click ? .click : .close)
                presenter.dismiss()
                self?.handleLink(link, action: action)
            }
        )
    }

    /// Ana thread'de çağrılır.
    private func handleLink(_ link: String?, action: PollidoLinkAction) {
        switch LinkPolicy.decide(link) {
        case .dismissOnly:
            return
        case .blocked(let reason):
            Log.warn("Popup linki açılmadı: \(reason)")
        case .open(let url):
            if let delegate = delegate, !delegate.pollido(shouldOpen: url, action: action) {
                Log.debug("Link uygulama tarafından yönetildi: \(url)")
                return
            }
            openURL(url)
        }
    }

    // MARK: - Platform varsayılanları

    static func defaultPresenter() -> PopupPresenting? {
        #if os(iOS)
        return PopupPresenter()
        #else
        return nil
        #endif
    }

    /// Test cihazı sonucu: ekranda kısa bir uyarı
    static func defaultNotify(_ notice: TestDeviceNotice) {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let host = top else {
            Log.debug(notice.title)
            return
        }
        let alert = UIAlertController(title: notice.title, message: notice.message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: notice.button, style: .default))
        host.present(alert, animated: true)
        #else
        Log.debug(notice.title)
        #endif
    }

    static func defaultOpenURL(_ url: URL) {
        #if os(iOS)
        UIApplication.shared.open(url, options: [:]) { opened in
            if !opened { Log.warn("Link açılamadı (uygulama yüklü değil olabilir): \(url)") }
        }
        #else
        Log.debug("Link açılacaktı: \(url)")
        #endif
    }
}
