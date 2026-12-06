import XCTest
@testable import PollidoSDK

/// Link kuralı, veri sınırları ve kimlik — backend kurallarıyla aynı olmalı
/// (utils/popupLink.js, utils/sdkPayload.js).
final class LinkPolicyTests: XCTestCase {
    func testOpensSafeLinks() {
        XCTAssertEqual(LinkPolicy.decide("https://site.com/sepet"), .open(URL(string: "https://site.com/sepet")!))
        XCTAssertEqual(LinkPolicy.decide("http://site.com"), .open(URL(string: "http://site.com")!))
        XCTAssertEqual(LinkPolicy.decide("myapp://urun/5"), .open(URL(string: "myapp://urun/5")!))
    }

    func testBlocksDangerousSchemes() {
        for link in ["javascript:alert(1)", " JaVa\tScRiPt:alert(1)", "data:text/html,x", "vbscript:x", "file:///etc/passwd", "blob:x"] {
            guard case .blocked = LinkPolicy.decide(link) else {
                return XCTFail("engellenmeliydi: \(link)")
            }
        }
    }

    func testDismissOnlyCases() {
        XCTAssertEqual(LinkPolicy.decide(nil), .dismissOnly)
        XCTAssertEqual(LinkPolicy.decide("   "), .dismissOnly)
        XCTAssertEqual(LinkPolicy.decide("app://cancel"), .dismissOnly, "kapatma linkinin varsayılanı")
        XCTAssertEqual(LinkPolicy.decide("APP://CANCEL"), .dismissOnly)
        XCTAssertEqual(LinkPolicy.decide("/sepet"), .dismissOnly, "site içi yolun uygulamada karşılığı yok")
    }

    func testRejectsWebAddressWithoutHost() {
        guard case .blocked = LinkPolicy.decide("https://") else { return XCTFail() }
    }
}

final class PayloadSanitizerTests: XCTestCase {
    func testEventNames() {
        XCTAssertEqual(PayloadSanitizer.eventName("Add To Cart", allowSystem: false), "Add To Cart")
        XCTAssertNil(PayloadSanitizer.eventName("", allowSystem: false))
        XCTAssertNil(PayloadSanitizer.eventName(String(repeating: "a", count: 65), allowSystem: false))
        XCTAssertNil(PayloadSanitizer.eventName("a\nb", allowSystem: false))
        XCTAssertNil(PayloadSanitizer.eventName("$purchase", allowSystem: false), "müşteri $ ile başlayan ad veremez")
        XCTAssertEqual(PayloadSanitizer.eventName("$purchase", allowSystem: true), "$purchase")
        XCTAssertNil(PayloadSanitizer.eventName("$admin", allowSystem: true), "uydurma sistem olayı")
    }

    func testPropertiesKeepFlatValuesAndDropTheRest() {
        let props = PayloadSanitizer.properties([
            "sku": "X1",
            "qty": 2,
            "price": 249.9,
            "gift": false,
            "note": NSNull(),
            "items": [["sku": 1]],          // liste: atılır
            "meta": ["a": 1],                // iç içe: atılır
            "a.b": 1,                        // geçersiz ad: atılır
            "$where": "1",                   // geçersiz ad: atılır
            "nan": Double.nan,               // geçersiz sayı: atılır
        ])
        XCTAssertEqual(props, [
            "sku": .string("X1"),
            "qty": .int(2),
            "price": .double(249.9),
            "gift": .bool(false),
            "note": .null,
        ])
    }

    func testObjectiveCBooleansStayBooleans() {
        let props = PayloadSanitizer.properties(["yes": NSNumber(value: true), "one": NSNumber(value: 1)])
        XCTAssertEqual(props["yes"], .bool(true))
        XCTAssertEqual(props["one"], .int(1))
    }

    func testLongTextIsShortened() {
        let props = PayloadSanitizer.properties([
            "title": String(repeating: "t", count: 900),
            "url": "https://s.com/" + String(repeating: "u", count: 3000),
        ])
        guard case .string(let title) = props["title"], case .string(let url) = props["url"] else { return XCTFail() }
        XCTAssertEqual(title.count, 500)
        XCTAssertEqual(url.count, 2048)
    }

    func testAtMostThirtyProperties() {
        var raw: [String: Any] = [:]
        for i in 0..<40 { raw["k\(i)"] = i }
        XCTAssertEqual(PayloadSanitizer.properties(raw).count, 30)
    }

    func testUserId() {
        XCTAssertEqual(PayloadSanitizer.userId(" musteri-123 "), "musteri-123")
        XCTAssertNil(PayloadSanitizer.userId(""))
        XCTAssertNil(PayloadSanitizer.userId(String(repeating: "u", count: 129)))
    }
}

final class IdentityTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "PollidoIdentityTests")!
        defaults.removePersistentDomain(forName: "PollidoIdentityTests")
    }

    func testAnonymousIdIsStableAndValid() {
        let identity = Identity(defaults: defaults)
        let first = identity.anonymousId
        XCTAssertTrue(first.hasPrefix("ios_"))
        XCTAssertTrue(Identity.isValidId(first), first)
        XCTAssertEqual(Identity(defaults: defaults).anonymousId, first, "uygulama yeniden açılınca aynı kalmalı")
    }

    func testInvalidStoredIdIsReplaced() {
        defaults.set("bozuk kimlik!", forKey: Identity.anonymousIdKey)
        XCTAssertTrue(Identity(defaults: defaults).anonymousId.hasPrefix("ios_"))
    }

    func testUserIdPersistsUntilReset() {
        let identity = Identity(defaults: defaults)
        identity.userId = "musteri-1"
        XCTAssertEqual(Identity(defaults: defaults).userId, "musteri-1")
        identity.userId = nil
        XCTAssertNil(Identity(defaults: defaults).userId)
    }
}
