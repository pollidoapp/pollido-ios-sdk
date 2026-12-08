import XCTest
@testable import PollidoNotificationService

final class RichPushTests: XCTestCase {
    func testImageURLReadsPollidoImage() {
        let info: [AnyHashable: Any] = ["pollido": ["pushId": "1", "image": "https://cdn.site.com/a.jpg"]]
        XCTAssertEqual(PollidoRichPush.imageURL(from: info)?.absoluteString, "https://cdn.site.com/a.jpg")
    }

    func testImageURLRejectsMissingOrUnsafe() {
        XCTAssertNil(PollidoRichPush.imageURL(from: [:]))
        XCTAssertNil(PollidoRichPush.imageURL(from: ["pollido": ["pushId": "1"]]))
        XCTAssertNil(PollidoRichPush.imageURL(from: ["pollido": ["image": "http://site.com/a.jpg"]]))
        XCTAssertNil(PollidoRichPush.imageURL(from: ["pollido": ["image": "file:///etc/passwd"]]))
        XCTAssertNil(PollidoRichPush.imageURL(from: ["pollido": ["image": "https://"]]))
        XCTAssertNil(PollidoRichPush.imageURL(from: ["pollido": ["image": 42]]))
        XCTAssertNil(PollidoRichPush.imageURL(from: ["image": "https://site.com/a.jpg"]))
    }

    func testFileExtensionFromMimeOrURL() {
        let url = URL(string: "https://site.com/gorsel")!
        XCTAssertEqual(PollidoRichPush.fileExtension(mimeType: "image/jpeg", url: url), "jpg")
        XCTAssertEqual(PollidoRichPush.fileExtension(mimeType: "image/png; charset=binary", url: url), "png")
        XCTAssertEqual(PollidoRichPush.fileExtension(mimeType: "image/gif", url: url), "gif")
        XCTAssertNil(PollidoRichPush.fileExtension(mimeType: "text/html", url: url))
        XCTAssertNil(PollidoRichPush.fileExtension(mimeType: nil, url: url))
        XCTAssertNil(PollidoRichPush.fileExtension(mimeType: "text/html", url: URL(string: "https://site.com/a.png")!))
        XCTAssertEqual(PollidoRichPush.fileExtension(mimeType: nil, url: URL(string: "https://site.com/a.JPEG")!), "jpg")
        XCTAssertEqual(PollidoRichPush.fileExtension(mimeType: "application/octet-stream", url: URL(string: "https://site.com/a.png")!), "png")
    }
}
