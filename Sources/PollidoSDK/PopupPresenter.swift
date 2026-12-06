#if os(iOS)
import UIKit
import WebKit

/// Backend'in ürettiği popup HTML'ini (utils/popup/app.js) uygulamanın üstünde,
/// ayrı bir pencerede, şeffaf bir WKWebView içinde gösterir.
///
/// Güvenlik:
///   - Popup içindeki hiçbir link web görünümünün içinde açılmaz; tüm gezinmeler engellenir.
///   - Buton ve kapatma tıklamaları (`data-mh-action`) bir köprü script'iyle uygulamaya iletilir;
///     link, uygulama tarafında LinkPolicy kuralından geçer.
final class PopupPresenter: NSObject, PopupPresenting {
    private var window: UIWindow?
    private var webView: WKWebView?
    private var onLoad: (() -> Void)?
    private var onAction: ((PollidoLinkAction, String?) -> Void)?
    private var didLoad = false
    private var didAct = false

    static let messageName = "pollido"

    /// Popup HTML'indeki `[data-mh-action]` öğelerine tıklanınca aksiyonu ve linki uygulamaya iletir.
    /// (Aynı adlar backend'de: utils/popup/shared.js; web SDK da aynılarını dinler.)
    static let bridgeScript = """
    (function () {
      document.addEventListener('click', function (event) {
        var el = event.target && event.target.closest ? event.target.closest('[data-mh-action]') : null;
        if (!el) return;
        event.preventDefault();
        event.stopPropagation();
        try {
          window.webkit.messageHandlers.pollido.postMessage({
            action: el.getAttribute('data-mh-action'),
            url: el.getAttribute('data-mh-url')
          });
        } catch (e) {}
      }, true);
    })();
    """

    var isShowing: Bool { window != nil }

    func show(html: String, onLoad: @escaping () -> Void, onAction: @escaping (PollidoLinkAction, String?) -> Void) {
        guard window == nil else { return }
        guard let scene = PopupPresenter.activeScene() else {
            Log.warn("Popup gösterilemedi: etkin bir pencere sahnesi yok")
            return
        }
        self.onLoad = onLoad
        self.onAction = onAction
        didLoad = false
        didAct = false

        let contentController = WKUserContentController()
        contentController.add(WeakScriptMessageHandler(self), name: PopupPresenter.messageName)
        contentController.addUserScript(
            WKUserScript(source: PopupPresenter.bridgeScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = contentController
        configuration.allowsInlineMediaPlayback = true
        configuration.websiteDataStore = .nonPersistent() // popup çerez/depolama bırakmaz

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = self
        webView.accessibilityViewIsModal = true

        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        webView.frame = controller.view.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.view.addSubview(webView)

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.backgroundColor = .clear
        window.rootViewController = controller
        window.isHidden = false

        self.window = window
        self.webView = webView
        webView.loadHTMLString(html, baseURL: nil)
    }

    func dismiss() {
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: PopupPresenter.messageName)
        window?.isHidden = true
        window = nil
        webView = nil
        onLoad = nil
        onAction = nil
    }

    private static func activeScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    fileprivate func receive(_ message: WKScriptMessage) {
        guard message.name == PopupPresenter.messageName, !didAct,
              let body = message.body as? [String: Any],
              let rawAction = body["action"] as? String,
              let action = PollidoLinkAction(rawValue: rawAction) else { return }
        didAct = true
        onAction?(action, body["url"] as? String)
    }
}

extension PopupPresenter: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Yalnızca popup HTML'inin kendisi (about:blank) yüklenebilir; başka hiçbir sayfaya gidilmez.
        let url = navigationAction.request.url?.absoluteString ?? ""
        let isInitialLoad = navigationAction.targetFrame?.isMainFrame == true
            && navigationAction.navigationType == .other
            && (url.isEmpty || url == "about:blank")
        decisionHandler(isInitialLoad ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !didLoad else { return }
        didLoad = true
        onLoad?()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Log.warn("Popup yüklenemedi: \(error.localizedDescription)")
        dismiss()
    }
}

/// WKUserContentController, mesaj alıcısını güçlü tutar; döngü olmasın diye araya zayıf bir aracı konur.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: PopupPresenter?

    init(_ target: PopupPresenter) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.receive(message)
    }
}
#endif
