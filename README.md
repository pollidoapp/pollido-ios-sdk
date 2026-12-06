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
3. Sürüm olarak **Up to Next Major Version** ve `1.0.0` seçin.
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
