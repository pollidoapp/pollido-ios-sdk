import SwiftUI
import UserNotifications
import PollidoSDK

/// Push bildirimleri için: cihaz anahtarını SDK'ya iletir, bildirime dokunulunca SDK'ya bildirir.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Pollido.setPushToken(deviceToken)
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("[Örnek] Bildirim kaydı başarısız: \(error.localizedDescription)")
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        Pollido.handleNotification(response.notification.request.content.userInfo)
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

@main
struct PollidoExampleApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                // Panelde "Test cihazı ekle" QR kodu okutulunca bu telefon test cihazı olur
                .onOpenURL { Pollido.handleURL($0) }
        }
    }
}

/// SDK'yı elle denemek için basit ekran. API adresini ve panelden aldığınız
/// `pk_test_` anahtarını girin.
struct ContentView: View {
    @AppStorage("apiBase") private var apiBase = "http://localhost:5001"
    @AppStorage("sdkKey") private var sdkKey = ""
    @State private var userId = "musteri-123"
    @State private var started = false
    @State private var log: [String] = []

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Başlat")) {
                    TextField("API adresi", text: $apiBase)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("SDK anahtarı (pk_...)", text: $sdkKey)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .accessibilityIdentifier("sdkKey")
                    Button("Pollido.start") { startSDK() }
                        .accessibilityIdentifier("start")
                    if started, let id = Pollido.anonymousId {
                        Text("Anonim kimlik: \(id)").font(.caption).foregroundColor(.secondary)
                    }
                }

                Section(header: Text("Olaylar")) {
                    Button("screen(\"Sepet\")  → popup açılır") { call("screen(\"Sepet\")") { Pollido.screen("Sepet") } }
                        .accessibilityIdentifier("screenSepet")
                    Button("screen(\"Anasayfa\")") { call("screen(\"Anasayfa\")") { Pollido.screen("Anasayfa") } }
                    Button("track(\"Add To Cart\")") {
                        call("track(\"Add To Cart\")") { Pollido.track("Add To Cart", properties: ["sku": "X1", "price": 249.9]) }
                    }
                    Button("purchase(orderId: \"SIP-1\")") { call("purchase") { Pollido.purchase(orderId: "SIP-1", properties: ["total": 250]) } }
                }

                Section(header: Text("Push")) {
                    Button("Bildirim izni iste") {
                        call("registerForPushNotifications") { Pollido.registerForPushNotifications() }
                    }
                    .accessibilityIdentifier("pushPermission")
                }

                Section(header: Text("Kullanıcı")) {
                    TextField("Kullanıcı numarası", text: $userId)
                        .autocapitalization(.none)
                    Button("identify") { call("identify(\(userId))") { Pollido.identify(userId) } }
                    Button("reset") { call("reset") { Pollido.reset() } }
                }

                Section(header: Text("Bu oturumda")) {
                    ForEach(log.reversed(), id: \.self) { Text($0).font(.caption.monospaced()) }
                }
            }
            .navigationTitle("Pollido SDK")
        }
        .onAppear {
            Pollido.debugLogging = true
            if !sdkKey.isEmpty { startSDK() }
        }
    }

    private func startSDK() {
        guard let url = URL(string: apiBase) else { return }
        Pollido.start(sdkKey: sdkKey.trimmingCharacters(in: .whitespacesAndNewlines), apiBase: url)
        started = true
        log.append("start (\(sdkKey.prefix(12))…)")
    }

    private func call(_ label: String, _ action: () -> Void) {
        action()
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        log.append("\(time)  \(label)")
    }
}
