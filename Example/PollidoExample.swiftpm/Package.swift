// swift-tools-version: 5.9
// Pollido iOS SDK örnek uygulaması (Xcode'da bu klasörü açın: PollidoExample.swiftpm).
// API adresini ve panelden aldığınız pk_test_ anahtarını uygulama ekranına girin.
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "PollidoExample",
    platforms: [.iOS("16.0")],
    products: [
        .iOSApplication(
            name: "PollidoExample",
            targets: ["AppModule"],
            bundleIdentifier: "com.pollido.example",
            displayVersion: "1.0",
            bundleVersion: "1",
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [.phone],
            supportedInterfaceOrientations: [.portrait]
        ),
    ],
    dependencies: [
        .package(name: "PollidoSDK", path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            dependencies: [.product(name: "PollidoSDK", package: "PollidoSDK")],
            path: "Sources"
        ),
    ]
)
