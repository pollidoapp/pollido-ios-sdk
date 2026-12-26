# Pollido iOS SDK

Pollido kampanyalarını iOS uygulamanızda popup olarak gösterir. Ekran ve olay bilgisini Pollido'ya
gönderir ve satışları ilgili kampanyalara yazar.

- iOS 13 ve üzeri
- Başka bir pakete bağımlılığı yoktur

Ayrıntılı kurulum rehberi için Pollido geliştirici rehberindeki **Mobil uygulama → iOS SDK**
sayfasına bakın.

## Kurulum

1. Xcode'da **File → Add Package Dependencies…** menüsünü açın.
2. Arama alanına bu adresi yazın: `https://github.com/pollidoapp/pollido-ios-sdk`
3. Sürüm olarak **Up to Next Major Version** ve `1.1.0` seçin.
4. `PollidoSDK` ürününü uygulamanıza ekleyin.

## Kullanım

```swift
import PollidoSDK

// 1) Uygulama açılırken bir kez çağırın (AppDelegate veya SwiftUI App init)
Pollido.start(sdkKey: "pk_live_...", apiBase: URL(string: "https://api.pollido.com")!)

// 2) Her ekran açıldığında ekranın adını gönderin
Pollido.screen("Sepet")

// 3) Kullanıcı giriş yaptığında kendi sisteminizdeki kullanıcı numarasını gönderin
//    (e-posta veya telefon numarası göndermeyin)
Pollido.identify("musteri-123")

// 4) Hedefleme için olay gönderin (değerler metin, sayı veya true/false olmalıdır)
Pollido.track("Add To Cart", properties: ["sku": "X1", "price": 249.9])

// 5) Satış tamamlandığında gönderin
Pollido.purchase(orderId: "12345", properties: ["total": 249.9])

// 6) Kullanıcı çıkış yaptığında çağırın
Pollido.reset()
```

- **Anahtar:** Panelden aldığınız public anahtarı kullanın. Geliştirirken `pk_test_...`, canlıda
  `pk_live_...` ile başlayan anahtar kullanılır. `sk_` ile başlayan secret anahtarı uygulamaya
  asla eklemeyin. SDK bu anahtarla çalışmaz.
- **Ekran adları:** Aynı ekran için iOS ve Android uygulamanızda aynı adı kullanın.
- **Thread:** Fonksiyonları herhangi bir thread'den çağırabilirsiniz. Popup her zaman ana
  thread'de gösterilir.
- **Hata ayıklama:** Geliştirirken `Pollido.debugLogging = true` yazarsanız SDK ayrıntılı log
  yazar.

## Popup ve linkler

Popup, uygulamanızın üstünde açılır. Aynı anda yalnızca bir popup gösterilir. Gösterim, tıklama ve
kapatma bilgisi Pollido'ya otomatik gönderilir.

Popup butonu şu linkleri açabilir:

| Link | Açılır mı? |
|---|---|
| `https://` ve `http://` | Evet |
| Uygulama linki, örneğin `myapp://urun/5` | Evet |
| `javascript:`, `data:`, `vbscript:`, `file:`, `blob:` | Hayır, güvenlik nedeniyle engellenir |

Linkleri kendiniz yönetmek isterseniz, örneğin uygulama içinde bir ekrana yönlendirmek için:

```swift
final class LinkHandler: PollidoDelegate {
    func pollido(shouldOpen url: URL, action: PollidoLinkAction) -> Bool {
        if url.scheme == "myapp" {
            Router.open(url)   // kendi yönlendirmeniz
            return false       // SDK bu linki açmaz
        }
        return true            // diğer linkleri SDK açar
    }
}

let linkHandler = LinkHandler()
Pollido.delegate = linkHandler   // SDK bu nesneyi tutmaz, siz saklayın
```

## Push bildirimleri

1. Pollido panelinde **Ayarlar › Projeler › (mobil uygulama) › Push** penceresine Apple anahtarınızı (`.p8`, Key ID, Team ID, Bundle ID) ekleyin.
2. Xcode'da **Signing & Capabilities › + Capability › Push Notifications** ekleyin.
3. İzin isteyin, Apple'ın verdiği cihaz anahtarını SDK'ya iletin ve bildirime dokunulunca SDK'ya bildirin:

```swift
// didFinishLaunching içinde, Pollido.start'tan sonra
UNUserNotificationCenter.current().delegate = self
Pollido.registerForPushNotifications()

func application(_ application: UIApplication,
                 didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    Pollido.setPushToken(deviceToken)
}

func userNotificationCenter(_ center: UNUserNotificationCenter,
                            didReceive response: UNNotificationResponse,
                            withCompletionHandler completionHandler: @escaping () -> Void) {
    Pollido.handleNotification(response.notification.request.content.userInfo)
    completionHandler()
}
```

Cihaz, `identify` ile verilen kullanıcıya bağlanır ve `reset` ile ayrılır. Kullanıcı uygulamanızda bildirimleri kapatırsa `Pollido.removePushToken()` çağırın. Bildirimler müşterinin sunucusundan `POST /api/v1/push/send` ile gönderilir.

### Bildirimde görsel (isteğe bağlı)

iPhone bildirimdeki görseli kendisi indirmez. Görselli bildirimlerin görselle gösterilmesi için uygulamanıza bir bildirim eklentisi ekleyin; eklenti yoksa bildirim yine gelir, yalnızca görsel görünmez.

1. Xcode'da **File › New › Target › Notification Service Extension** seçin.
2. Yeni eklenti hedefine bu paketteki **PollidoNotificationService** kitaplığını ekleyin (ana `PollidoSDK` gerekmez).
3. Eklentideki `NotificationService.swift` dosyasını şununla değiştirin:

```swift
import PollidoNotificationService

class NotificationService: PollidoNotificationService {}
```

Eklenti yalnızca görselli Pollido bildirimlerinde görseli indirip ekler (yalnızca `https`, en çok 10 MB, JPEG/PNG/GIF/HEIC); diğer bildirimler olduğu gibi gösterilir. Görsel zamanında inmezse bildirim görselsiz gösterilir. Kendi eklentiniz zaten varsa `didReceive` içinde `PollidoRichPush.handle(request, contentHandler: contentHandler)` çağırın; `false` dönerse bildirimi siz tamamlarsınız.

### Test cihazı (isteğe bağlı)

Panelden kampanya testlerini kendi telefonunuza göndermek için telefonunuzu test cihazı olarak ekleyebilirsiniz. Bunun için uygulamanızın Xcode'da **Info › URL Types** bölümünde bir adres şeması olmalı (örneğin `myapp`). SDK bu şemayı okur ve bildirim anahtarıyla birlikte Pollido'ya kendisi bildirir. Uygulama bir adresle açıldığında adresi SDK'ya iletin:

```swift
// SwiftUI
WindowGroup {
    ContentView()
        .onOpenURL { Pollido.handleURL($0) }
}

// UIKit (SceneDelegate)
func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    URLContexts.forEach { Pollido.handleURL($0.url) }
}
```

Kurulumdan sonra uygulamayı telefonda bir kez açıp bildirim izni verin. Ardından panelde **Ayarlar › Projeler › (mobil uygulama) › Push › Test cihazları** bölümünde cihaza bir ad verin ve QR kodu telefonunuzun kamerasıyla okutun. `handleURL` yalnızca Pollido'nun test adresini işler; diğer adreslerde `false` döner.

## Veri

- SDK cihaza rastgele bir kimlik verir ve bunu `UserDefaults` içinde saklar. Uygulama silinince
  kimlik de silinir.
- Gönderdiğiniz veri Pollido'nun sınırlarına göre otomatik düzenlenir:
  - Olay adı en fazla 64 karakter olabilir ve `$` ile başlayamaz.
  - Bir olayda en fazla 30 alan olabilir. Liste ve iç içe alanlar gönderilmez.
  - Uzun metinler kısaltılır.
  - Gönderilmeyen alanlar için konsola uyarı yazılır.

## Örnek uygulama

`Example/PollidoExample.swiftpm` klasörünü Xcode'da açıp simülatörde çalıştırabilirsiniz. Uygulama
ekranına API adresini ve `pk_test_` anahtarınızı girin, **Pollido.start** ve ardından
**screen("Sepet")** butonuna basın.

## Testler

```bash
swift test
```

## Lisans

[Apache License 2.0](LICENSE). Copyright 2026 Pollido.
