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

    init(identity: Identity = Identity(),
         session: URLSession = .shared,
         makePresenter: @escaping () -> PopupPresenting? = PollidoCore.defaultPresenter,
         openURL: @escaping (URL) -> Void = PollidoCore.defaultOpenURL) {
        self.identity = identity
        self.session = session
        self.makePresenter = makePresenter
        self.openURL = openURL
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
        }
    }

    func identify(_ userId: String) {
        guard let value = PayloadSanitizer.userId(userId) else { return }
        queue.async { self.identity.userId = value }
    }

    func reset() {
        queue.async { self.identity.userId = nil }
        Log.debug("Kullanıcı numarası silindi (reset)")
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
