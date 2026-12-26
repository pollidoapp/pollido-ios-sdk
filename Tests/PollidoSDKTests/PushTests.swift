import XCTest
@testable import PollidoSDK

/// Push: cihaz anahtarının kaydı (kullanıcı değişince güncellenmesi), kaldırılması,
/// bildirime dokunulunca açılma bildirimi ve link açma.
final class PushTests: XCTestCase {
    private var core: PollidoCore!
    private var opened: [URL] = []
    private var notices: [TestDeviceNotice] = []
    private var session: URLSession!
    private var defaults: UserDefaults!
    private let pushId = "65a1b2c3d4e5f6a7b8c9d0e3"
    private let token = Data([0xde, 0xad, 0xbe, 0xef, 0x01])

    override func setUp() {
        MockServer.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockServer.self]
        session = URLSession(configuration: configuration)
        defaults = UserDefaults(suiteName: "PollidoPushTests")!
        defaults.removePersistentDomain(forName: "PollidoPushTests")
        opened = []
        notices = []
        core = makeCore()
    }

    private func makeCore() -> PollidoCore {
        PollidoCore(identity: Identity(defaults: defaults), session: session,
                    makePresenter: { nil }, openURL: { [unowned self] url in self.opened.append(url) },
                    notify: { [unowned self] notice in self.notices.append(notice) })
    }

    private func start(_ core: PollidoCore) {
        core.start(sdkKey: "pk_test_abc", apiBase: URL(string: "https://api.test")!)
    }

    private func settle(_ seconds: TimeInterval = 0.5) {
        let done = expectation(description: "settle")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { done.fulfill() }
        wait(for: [done], timeout: seconds + 2)
    }

    private var tokenRequests: [MockServer.Captured] { MockServer.requests(endingWith: "/sdk/v1/push/token") }

    func testTokenIsSentAsHexWithPlatform() {
        start(core)
        core.setPushToken(token)
        settle()
        let request = try! XCTUnwrap(tokenRequests.first)
        XCTAssertEqual(request.headers["X-API-Key"], "pk_test_abc")
        XCTAssertEqual(request.json["pushToken"] as? String, "deadbeef01")
        XCTAssertEqual(request.json["platform"] as? String, "ios")
        XCTAssertEqual(request.json["sdkVersion"] as? String, Pollido.sdkVersion)
        XCTAssertTrue(request.json["userId"] is NSNull, "kullanıcı yoksa null gider")
    }

    func testTokenBeforeStartIsSentAfterStart() {
        core.setPushToken(token)
        settle()
        XCTAssertTrue(tokenRequests.isEmpty)
        start(core)
        settle()
        XCTAssertEqual(tokenRequests.count, 1)
    }

    func testIdentifyAndResetUpdateTheTokenOwner() {
        start(core)
        core.setPushToken(token)
        settle()
        core.identify("musteri-7")
        settle()
        core.identify("musteri-7") // aynı kullanıcı: tekrar gönderilmez
        settle()
        core.reset()
        settle()
        let users = tokenRequests.map { $0.json["userId"] as? String }
        XCTAssertEqual(users, [nil, "musteri-7", nil])
    }

    func testRemoveTokenStopsUpdates() {
        start(core)
        core.setPushToken(token)
        core.removePushToken()
        settle()
        XCTAssertEqual(MockServer.requests(endingWith: "/sdk/v1/push/token/remove").count, 1)
        core.identify("musteri-8")
        settle()
        XCTAssertEqual(tokenRequests.count, 1, "kaldırılan anahtar yeniden gönderilmez")
    }

    func testTappingPollidoNotificationReportsOpenAndOpensLink() {
        start(core)
        let handled = core.handleNotification(["aps": ["alert": "x"], "pollido": ["pushId": pushId, "link": "myapp://kampanya/5"]])
        settle()
        XCTAssertTrue(handled)
        let request = try! XCTUnwrap(MockServer.requests(endingWith: "/sdk/v1/push/opened").first)
        XCTAssertEqual(request.json["pushId"] as? String, pushId)
        XCTAssertEqual(opened, [URL(string: "myapp://kampanya/5")!])
    }

    func testOpenBeforeStartIsReportedAfterStart() {
        _ = core.handleNotification(["pollido": ["pushId": pushId]])
        settle()
        XCTAssertTrue(MockServer.requests(endingWith: "/push/opened").isEmpty)
        start(core)
        settle()
        XCTAssertEqual(MockServer.requests(endingWith: "/push/opened").count, 1)
    }

    func testOtherNotificationsAndDangerousLinksAreIgnored() {
        start(core)
        XCTAssertFalse(core.handleNotification(["aps": ["alert": "başka servis"]]))
        XCTAssertFalse(Pollido.isPollidoNotification(["aps": [:]]))
        XCTAssertTrue(Pollido.isPollidoNotification(["pollido": ["pushId": pushId]]))

        XCTAssertTrue(core.handleNotification(["pollido": ["pushId": pushId, "link": "javascript:alert(1)"]]))
        settle()
        XCTAssertTrue(opened.isEmpty)
    }

    func testDelegateCanHandlePushLinks() {
        final class PushDelegate: PollidoDelegate {
            var actions: [PollidoLinkAction] = []
            func pollido(shouldOpen url: URL, action: PollidoLinkAction) -> Bool {
                actions.append(action)
                return false
            }
        }
        let delegate = PushDelegate()
        core.delegate = delegate
        start(core)
        _ = core.handleNotification(["pollido": ["pushId": pushId, "link": "https://site.test/kampanya"]])
        settle()
        XCTAssertEqual(delegate.actions, [.push])
        XCTAssertTrue(opened.isEmpty, "delegate false dönerse SDK açmaz")
    }

    // MARK: - Test cihazı (QR kod)

    func testQRLinkPairsTestDeviceAndTellsTheUser() {
        start(core)
        let handled = core.handleURL(URL(string: "myapp://pollido/test-device?code=ab12cd34")!)
        settle()
        XCTAssertTrue(handled)
        let request = try! XCTUnwrap(MockServer.requests(endingWith: "/sdk/v1/push/test-device").first)
        XCTAssertEqual(request.json["code"] as? String, "AB12CD34")
        XCTAssertEqual(request.json["anonymousId"] as? String, core.currentAnonymousId)
        XCTAssertEqual(notices.count, 1)
        XCTAssertTrue(["Test cihazı eklendi", "Test device added"].contains(notices[0].title))
    }

    func testNoticeFollowsPhoneLanguage() {
        XCTAssertEqual(TestDeviceNotice.added(name: "Ayşe iPhone", turkish: true).message,
                       "Ayşe iPhone artık test bildirimlerini alabilir.")
        XCTAssertEqual(TestDeviceNotice.added(name: nil, turkish: false).message,
                       "This phone can now receive test notifications.")
        XCTAssertNotEqual(TestDeviceNotice.failed(codeRejected: true, turkish: true),
                          TestDeviceNotice.failed(codeRejected: false, turkish: true))
    }

    func testQRLinkBeforeStartIsSentAfterStart() {
        XCTAssertTrue(core.handleURL(URL(string: "myapp://pollido/test-device?code=AB12CD34")!))
        settle()
        XCTAssertTrue(MockServer.requests(endingWith: "/sdk/v1/push/test-device").isEmpty)
        start(core)
        settle()
        XCTAssertEqual(MockServer.requests(endingWith: "/sdk/v1/push/test-device").count, 1)
    }

    func testOtherLinksAreLeftToTheApp() {
        start(core)
        XCTAssertFalse(core.handleURL(URL(string: "myapp://urun/5")!))
        XCTAssertFalse(core.handleURL(URL(string: "myapp://pollido/test-device")!))
        XCTAssertFalse(core.handleURL(URL(string: "myapp://pollido/test-device?code=a%20b")!))
        settle()
        XCTAssertTrue(MockServer.requests(endingWith: "/sdk/v1/push/test-device").isEmpty)
    }

    func testFailedPairingShowsAMessage() {
        MockServer.status = 400
        start(core)
        core.handleURL(URL(string: "myapp://pollido/test-device?code=AB12CD34")!)
        settle()
        XCTAssertEqual(notices.count, 1)
        XCTAssertEqual(notices[0], .failed(codeRejected: true, turkish: TestDeviceNotice.phoneIsTurkish))
    }

    func testAppURLSchemeIsReadFromInfoPlistAndSentWithToken() {
        let info: [String: Any] = ["CFBundleURLTypes": [
            ["CFBundleURLSchemes": ["fb1234567", "com.googleusercontent.apps.abc"]],
            ["CFBundleURLSchemes": ["MyApp"]],
        ]]
        XCTAssertEqual(PollidoCore.urlScheme(in: info), "myapp")
        XCTAssertNil(PollidoCore.urlScheme(in: [:]))
        XCTAssertNil(PollidoCore.urlScheme(in: ["CFBundleURLTypes": [["CFBundleURLSchemes": ["https"]]]]))

        let withScheme = PollidoCore(identity: Identity(defaults: defaults), session: session,
                                     makePresenter: { nil }, openURL: { _ in }, notify: { _ in }, appURLScheme: "myapp")
        start(withScheme)
        withScheme.setPushToken(token)
        settle()
        XCTAssertEqual(tokenRequests.last?.json["urlScheme"] as? String, "myapp")
    }
}
