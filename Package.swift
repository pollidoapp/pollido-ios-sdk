// swift-tools-version:5.7
// Pollido iOS SDK
//
// Kurulum (müşteri uygulaması): Xcode → File → Add Package Dependencies → bu paketin adresi.
// macOS platformu yalnızca çekirdek kodun (ağ, kimlik, veri sınırları, link kuralları)
// Mac'te `swift test` ile test edilebilmesi için var; popup gösterimi yalnızca iOS'ta derlenir.
import PackageDescription

let package = Package(
    name: "PollidoSDK",
    platforms: [.iOS(.v13), .macOS(.v11)],
    products: [
        .library(name: "PollidoSDK", targets: ["PollidoSDK"]),
        // Bildirim eklentisi (Notification Service Extension) hedefine eklenir: push görselini indirir
        .library(name: "PollidoNotificationService", targets: ["PollidoNotificationService"]),
    ],
    targets: [
        .target(
            name: "PollidoSDK",
            // Apple gizlilik bildirimi: SDK'nın topladığı veriler ve UserDefaults kullanımı (CA92.1)
            resources: [.copy("Resources/PrivacyInfo.xcprivacy")]
        ),
        .target(name: "PollidoNotificationService"),
        .testTarget(name: "PollidoSDKTests", dependencies: ["PollidoSDK", "PollidoNotificationService"]),
    ]
)
