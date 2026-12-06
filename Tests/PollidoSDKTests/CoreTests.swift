import XCTest
@testable import PollidoSDK

/// Ağ isteklerini yakalayan sahte sunucu: SDK'nın backend'e tam olarak ne gönderdiği kontrol edilir.
final class MockServer: URLProtocol {
    struct Captured {
        let method: String
        let path: String
        let headers: [String: String]
        let json: [String: Any]
    }

    static var captured: [Captured] = []
    static var evaluateResponse: [String: Any] = ["success": true, "campaigns": []]
    static var status = 200
    private static let lock = NSLock()

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        captured = []
        evaluateResponse = ["success": true, "campaigns": []]
        status = 200
    }

    static func requests(endingWith suffix: String) -> [Captured] {
        lock.lock(); defer { lock.unlock() }
        return captured.filter { $0.path.hasSuffix(suffix) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // URLProtocol'de gövde httpBodyStream olarak gelir
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                body.append(buffer, count: n)
            }
            stream.close()
        }
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        let path = request.url?.path ?? ""
        MockServer.lock.lock()
        MockServer.captured.append(Captured(method: request.httpMethod ?? "", path: path,
                                            headers: request.allHTTPHeaderFields ?? [:], json: json))
        let status = MockServer.status
        let payload: [String: Any] = path.hasSuffix("/evaluate") ? MockServer.evaluateResponse : ["success": true]
        MockServer.lock.unlock()

        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: payload))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Ekrana bir şey çizmeyen sahte popup gösterici: SDK'nın onu nasıl kullandığı izlenir.
final class FakePresenter: PopupPresenting {
    var isShowing = false
    var shownHTML: [String] = []
    var onLoad: (() -> Void)?
    var onAction: ((PollidoLinkAction, String?) -> Void)?

    func show(html: String, onLoad: @escaping () -> Void, onAction: @escaping (PollidoLinkAction, String?) -> Void) {
        isShowing = true
        shownHTML.append(html)
        self.onLoad = onLoad
        self.onAction = onAction
    }

    func dismiss() { isShowing = false }
}

final class Delegate: PollidoDelegate {
    var answer = true
    var asked: [URL] = []
    func pollido(shouldOpen url: URL, action: PollidoLinkAction) -> Bool {
        asked.append(url)
        return answer
    }
}

final class CoreTests: XCTestCase {
    private var core: PollidoCore!
    private var presenter: FakePresenter!
    private var opened: [URL] = []
    private let campaignId = "65a1b2c3d4e5f6a7b8c9d0e1"
    private let experienceId = "65a1b2c3d4e5f6a7b8c9d0e2"

    override func setUp() {
        MockServer.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockServer.self]
        let defaults = UserDefaults(suiteName: "PollidoCoreTests")!
        defaults.removePersistentDomain(forName: "PollidoCoreTests")
        presenter = FakePresenter()
        opened = []
        core = PollidoCore(
            identity: Identity(defaults: defaults),
            session: URLSession(configuration: configuration),
            makePresenter: { [unowned self] in self.presenter },
            openURL: { [unowned self] url in self.opened.append(url) }
        )
        core.start(sdkKey: "pk_test_abc", apiBase: URL(string: "https://api.test")!)
    }

    /// Kuyruktaki işler, ağ yanıtları ve ana thread işleri bitene kadar bekle
    private func settle(_ seconds: TimeInterval = 0.5) {
        let done = expectation(description: "settle")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { done.fulfill() }
        wait(for: [done], timeout: seconds + 2)
    }

    private func givenCampaign(redirect: String = "https://site.test/sepet") {
        MockServer.evaluateResponse = [
            "success": true,
            "campaigns": [["id": campaignId, "experienceId": experienceId, "html": "<p>popup \(redirect)</p>"]],
        ]
    }

    func testScreenSendsScreenViewWithPlatformAndKey() {
        core.identify("musteri-1")
        core.screen("Sepet", properties: [:])
        settle()

        let request = try! XCTUnwrap(MockServer.requests(endingWith: "/sdk/v1/campaigns/evaluate").first)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.headers["X-API-Key"], "pk_test_abc")
        XCTAssertEqual(request.json["platform"] as? String, "ios")
        XCTAssertEqual(request.json["sdkVersion"] as? String, Pollido.sdkVersion)
        XCTAssertEqual(request.json["userId"] as? String, "musteri-1")
        XCTAssertTrue((request.json["anonymousId"] as? String ?? "").hasPrefix("ios_"))
        let event = request.json["event"] as? [String: Any]
        XCTAssertEqual(event?["name"] as? String, "$screen_view")
        XCTAssertEqual((event?["properties"] as? [String: Any])?["screen"] as? String, "Sepet")
    }

    func testPurchaseAddsOrderId() {
        core.purchase(orderId: "SIP-1", properties: ["total": 250])
        settle()
        let event = MockServer.requests(endingWith: "/evaluate").first?.json["event"] as? [String: Any]
        XCTAssertEqual(event?["name"] as? String, "$purchase")
        let props = event?["properties"] as? [String: Any]
        XCTAssertEqual(props?["orderId"] as? String, "SIP-1")
        XCTAssertEqual(props?["total"] as? Int, 250)
    }

    func testInvalidEventsAreNotSent() {
        core.track("$purchase", properties: [:])      // müşteri sistem olayı uyduramaz
        core.track("", properties: [:])
        settle()
        XCTAssertTrue(MockServer.requests(endingWith: "/evaluate").isEmpty)
    }

    func testNothingIsSentWithoutValidStart() {
        MockServer.reset()
        let other = PollidoCore(identity: Identity(defaults: UserDefaults(suiteName: "PollidoCoreTests2")!),
                                session: URLSession(configuration: { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [MockServer.self]; return c }()),
                                makePresenter: { nil }, openURL: { _ in })
        other.start(sdkKey: "sk_live_gizli", apiBase: URL(string: "https://api.test")!) // secret anahtar reddedilir
        other.track("Add To Cart", properties: [:])
        settle()
        XCTAssertTrue(MockServer.captured.isEmpty)
    }

    func testCampaignIsShownImpressionAndClickReportedLinkOpened() {
        givenCampaign()
        core.track("Add To Cart", properties: [:])
        settle()
        XCTAssertEqual(presenter.shownHTML.count, 1)

        presenter.onLoad?()
        settle()
        let impression = MockServer.requests(endingWith: "/sdk/v1/campaigns/\(campaignId)/impression")
        XCTAssertEqual(impression.count, 1)
        XCTAssertEqual(impression.first?.json["experienceId"] as? String, experienceId)

        presenter.onAction?(.click, "https://site.test/sepet")
        settle()
        XCTAssertEqual(MockServer.requests(endingWith: "/\(campaignId)/click").count, 1)
        XCTAssertFalse(presenter.isShowing, "tıklamadan sonra popup kapanır")
        XCTAssertEqual(opened, [URL(string: "https://site.test/sepet")!])
    }

    func testOnlyOnePopupAtATime() {
        givenCampaign()
        core.track("A", properties: [:])
        settle()
        core.track("B", properties: [:])
        settle()
        XCTAssertEqual(presenter.shownHTML.count, 1)
    }

    func testDefaultCloseLinkOnlyCloses() {
        givenCampaign()
        core.track("A", properties: [:])
        settle()
        presenter.onAction?(.close, "app://cancel")
        settle()
        XCTAssertEqual(MockServer.requests(endingWith: "/\(campaignId)/close").count, 1)
        XCTAssertTrue(opened.isEmpty)
    }

    func testDangerousLinkIsNeverOpened() {
        givenCampaign(redirect: "javascript:alert(1)")
        core.track("A", properties: [:])
        settle()
        presenter.onAction?(.click, "javascript:alert(1)")
        settle()
        XCTAssertTrue(opened.isEmpty)
    }

    func testDelegateCanHandleLinksItself() {
        let delegate = Delegate()
        delegate.answer = false
        core.delegate = delegate
        givenCampaign()
        core.track("A", properties: [:])
        settle()
        presenter.onAction?(.click, "myapp://urun/5")
        settle()
        XCTAssertEqual(delegate.asked, [URL(string: "myapp://urun/5")!])
        XCTAssertTrue(opened.isEmpty, "uygulama 'ben açarım' dedi")
    }

    func testMalformedCampaignIdIsNotUsedInURL() {
        MockServer.evaluateResponse = ["success": true, "campaigns": [["id": "../../admin", "html": "<p>x</p>"]]]
        core.track("A", properties: [:])
        settle()
        presenter.onLoad?()
        settle()
        XCTAssertTrue(MockServer.captured.allSatisfy { !$0.path.contains("admin") })
    }
}
