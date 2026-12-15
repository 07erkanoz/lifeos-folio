# Hat ↔ Folio entegrasyonu (müvekkil kartı)

Bu belge hem **Hat** (`07erkanoz/hatki-iler`, `docs/FOLIO-ENTEGRASYONU.md`) hem **Folio** (`07erkanoz/lifeos-folio`, `docs/HAT-ENTEGRASYONU.md`) deposunda aynıdır. İki ayrı oturum açılır: biri Folio tarafını, biri Hat tarafını yapar. Tasarım kullanıcı tarafından onaylandı (4 Aralık 2026); yapılacak işler ve müvekkil başına anahtar 10 Aralık 2026'da eklendi (52d).

Kural: birleştirme (merge), sürüm ve telefona kurulum her zaman kullanıcının açık onayıyla. Görsel değişiklikten önce mockup; aşağıdaki mockuplar onaylı olanlardır, onlardan sapma olacaksa önce yeni mockup.

## Amaç

Kira Takip'te yapılanın aynısı, daha geniş veriyle: bir müvekkil aradığında ya da Hat'tan aranınca Hat, Folio'daki müvekkil bilgisini gösterir (dosyalar, yaklaşan duruşmalar, yapılacak işler, süreler, hesap, notlar). Her müvekkil için ayrı açılıp kapanır. Görüşme sırasında ya da sonunda isteğe bağlı not yazılır, Folio'da ilgili dosyanın notlarına "Telefon görüşmesi" olarak düşer. Not zorunlu değildir; hiçbir şey zorlanmaz.

## Mockuplar

| Dosya | İçerik |
|---|---|
| `52-folio-muvekkil.png` | Gelen arama (kilit açık / kilitli / hem müvekkil hem kiracı), Fold'da görüşme notu, özet |
| `52b-folio-muvekkil-dosyalar.png` | 12 dosyalı müvekkil: gelen arama özeti, telefonda müvekkil sayfası, Fold'da Dosyalar (açık dosya), Takvim, Hesap, Notlar, 12 dosya arasında not formu |
| `52c-folio-durusma-ayarlar.png` | Yaklaşan duruşmalar bölümü, Takvim süzgeci, **Ayarlar › Folio (genel)**, **kişi sayfası › Folio görünümü (kişiye özel)** |
| `52d-folio-isler-hatta-goster.png` | Kartta **Yapılacak işler** bölümü, Folio müvekkil kartında **"Arayınca Hat'ta göster"** (başta açık), Hat ayarında "Yapılacak işler" adedi |

Hat deposunda `docs/folio-mockup/`, Folio deposunda `docs/hat-mockup/` altında. Kira için daha önceki mockuplar (`51*`) aynı yerleşimin kaynağıdır.

![52](hat-mockup/52-folio-muvekkil.png)
![52b](hat-mockup/52b-folio-muvekkil-dosyalar.png)
![52c](hat-mockup/52c-folio-durusma-ayarlar.png)
![52d](hat-mockup/52d-folio-isler-hatta-goster.png)

Daha sade bir tek liste ("Sıradakiler") denendi, kullanıcı ayrı bölümlü 52d düzenini seçti (10 Aralık 2026).

## Gizlilik (ikisi için de zorunlu)

- Gizli notlar (`Client.noteSecret`, `CaseNote.secret`) **hiçbir koşulda** sağlayıcıdan çıkmaz.
- Folio'da "Hat'a müvekkil bilgisi ver" **varsayılan kapalı**; "Para bilgisini de ver" **varsayılan kapalı**. Kapalıyken sağlayıcı boş döner.
- Folio'da her müvekkilin kartında **"Arayınca Hat'ta göster"** (varsayılan **açık**). Kapatılan müvekkil için sağlayıcı hiçbir satır vermez (numara sorgusunda da yok sayılır).
- Kilit ekranında Hat varsayılan olarak yalnız "Folio · müvekkil" yazar (ayardan: hiçbir şey / müvekkil yazısı / duruşma tarihi). Dosya no, mahkeme, karşı taraf, not, para kilitliyken görünmez.
- Android bildiriminde Folio bilgisi hiç yer almaz.
- Hat veriyi diske yazmaz; yalnız bellekte, arama süresince ve Aramalar listesi için ad önbelleği olarak tutar.
- İki taraf karşılıklı imza doğrular (aşağıda).

---

## A. Folio tarafı (Flutter, Android)

Paketler: `com.erkanoz.evrak_convert` (normal), `com.erkanoz.lifeos_ofis` (ofis sürümü). İkisi de aynı sağlayıcıyı taşır.

### A1. İnceleme
- Müvekkil kartı: `lib/services/clients/client.dart` (`telefon`, `telefon2`, `caseNotes`, `noteSecret`, `hidden`, `removed`, `absorbed`).
- Yapılacak işler: `lib/services/office/office_task.dart` (`OfficeTask`: `title`, `dueDay`, `priority`, `cases` → `TaskCase.caseKey/number/court`, aşama `TaskStage`), `lib/ui/office/tasks_page.dart`.
- Dosyalar, duruşmalar, süreler: `PortalDatabase` (`cases()`, `hearings()`, `deadlines()`), `lib/services/clients/client_overview.dart` (`clientGlances`, `stageOf`, `stageLabel`, `caseKindOf`, `otherSide`).
- Para: `caseAccounts`, `lib/services/clients/fee_reminders.dart`.
- Verinin Android'de nerede durduğu (sqlite dosya yolu, JSON). Sağlayıcı **Flutter motoru çalışmıyorken de** cevap vermeli: Kotlin'den doğrudan sqlite/JSON okumak ya da başka sağlam bir yol; seçimin gerekçesi PR'da yazılsın. Senkron kuralları (`docs/senkron-plan.md`, HLC/`versions`) bozulmamalı.

### A2. Sağlayıcı ve imza
- Authority önerisi: `<applicationId>.hat` (ör. `com.erkanoz.evrak_convert.hat`).
- Yalnız Hat'a cevap verir: `getCallingPackage() == "com.erkan.hat.telefon"` ve `packageManager.hasSigningCertificate(..., CERT_INPUT_SHA256)` ile
  **Hat SHA-256:** `EF64844C295B072B26CA9D2A49702ACB7F327CD3712C1030B9BA77080C053B12`
- Manifest: `<queries><package android:name="com.erkan.hat.telefon"/></queries>`.
- Folio'nun **yayın imzasının SHA-256'sı** raporda verilmeli; Hat onu doğrulayacak.

### A3. Sözleşme (öneri — daha iyisi önerilirse gerekçesiyle)
Tüm tarihler epoch ms (`*_MS`), tutarlar biçimlenmiş metin + ham sayı (kuruş) birlikte. Numara eşleşmesi: son 10 hane.

| URI | Dönen |
|---|---|
| `muvekkil?numara=a,b,…` | Toplu. Her satır: `NUMARA` (sorulan), `MID`, `AD`, `KURUM` (0/1), `DOSYA`, `ACIK`, `ISTINAF`, `DURDURULMUS`, `GUNCELLEME_MS` |
| `muvekkil/<MID>/dosyalar` | `DOSYA_KEY`, `NO` (2025/412 E.), `BIRIM` (mahkeme/daire), `TUR`, `KARSI`, `DURUM` (`stageOf`: open/stopped/appeal/closed), `DURUM_YAZI` (`stageLabel`), `DURUSMA_MS`, `DURUSMA_ISLEM`, `SURE_MS`, `SURE_TUR`, `SON_EVRAK`, `SON_EVRAK_MS`, `SON_NOT` (gizli değilse), `SON_NOT_MS` |
| `muvekkil/<MID>/isler` | Bitmemiş işler (Tamamlandı/İptal yok), önce Acil, sonra son güne göre: `IS_ID`, `METIN` (görev başlığı), `DOSYA_KEY`, `NO`, `BIRIM`, `ASAMA` (given/running/review), `ASAMA_YAZI`, `ONCELIK` (normal/high/urgent), `SON_MS` (yoksa 0). Görevin notu ve kime verildiği gelmez. |
| `muvekkil/<MID>/takvim?gun=60` | `TUR` (durusma/sure/taksit/is), `ZAMAN_MS`, `DOSYA_KEY`, `NO`, `BIRIM`, `ISLEM`, `KARSI`, `TUTAR` (taksitte) |
| `muvekkil/<MID>/hesap` | Para izni açıksa. Özet satırı (`DOSYA_KEY` boş) + dosya başına: `UCRET`, `ODENEN`, `KALAN`, `GECIKEN`, `GECIKEN_ADET`, `SIRADAKI_MS`, `MASRAF_AVANS` |
| `muvekkil/<MID>/notlar` | Gizli olmayan notlar, yeniden eskiye: `DOSYA_KEY` (boş = genel), `NO`, `METIN`, `ZAMAN_MS`, `TELEFON` (0/1) |
| `gorusme` (insert) / `gorusme/<id>` (update, delete) | Görüşme notu taslağı. Alanlar: `MID`, `DOSYA_KEYLER` (virgüllü; boş = genel müvekkil notu), `NOT`, `BASLANGIC_MS`, `SURE_SN`, `YON` (gelen/giden), `CEVAPLANDI`, `HAT_ID` (UUID), `HATIRLAT` (yok/durusma_once/tarih), `HATIRLAT_MS`. `BITTI=1` ile kesinleşir; delete iptal eder. |

Kesinleşen not: seçilen her dosyanın `caseNotes`'una (ya da dosyasızsa müvekkil notuna) **"Telefon görüşmesi · 04.12 10:42 · 6 dk"** başlığıyla düşer, senkron kurallarıyla yazılır. `HAT_ID` ile çift kayıt olmaz. Hatırlatma seçildiyse Folio'nun kendi hatırlatma/ajanda yapısına eklenir.

### A4. Folio ayarları
- "Hat'a müvekkil bilgisi ver" (varsayılan **kapalı**)
- "Para bilgisini de ver" (varsayılan **kapalı**)
- "Hat'tan görüşme notu al" (varsayılan açık)
- Müvekkil kartında (kişi düzenle, "Mesajla bilgilendirilmek istiyor"un altında) **"Arayınca Hat'ta göster"**, her müvekkilde varsayılan **açık**; müvekkil kartıyla birlikte senkron edilir (alan alan eşitleme kuralı). Müvekkiller listesinde yalnız kapalı olanlarda küçük "Hat'ta gizli" işareti (52d orta).
Ofis sürümünde (`lifeos_ofis`) aynı ayarlar; büro paylaşımlı müvekkillerde yalnız bu cihazın görebildiği veri.

### A5. Testler
İmza reddi; ayar kapalıyken boş; "Hat'ta göster" kapalı müvekkilde hiçbir URI'nin satır vermemesi; `isler`'de bitmiş/iptal görevin gelmemesi ve sıralama; gizli notun asla gelmemesi; numara eşleşmesi (0532…, +90 532…, 532…); `hidden`/`removed` müvekkil; para izni kapalıyken `hesap` boş; not kesinleşmesi, iptal, `HAT_ID` ile çift kayıt önleme.

### A6. Bitince
Ayrı dal + PR (`07erkanoz/lifeos-folio`). Raporda: PR bağlantısı, **kesin sözleşme** (URI, sütun adları, türler), Folio imza SHA-256'sı, test sonuçları. Birleştirme ve telefona kurulum kullanıcı onayıyla.

### A7. Kesin sözleşme (Folio tarafı yapıldı, 10 Aralık 2026)

- **Authority:** `com.erkanoz.evrak_convert.hat` (ofis sürümünde `com.erkanoz.lifeos_ofis.hat`). Sağlayıcı `HatSaglayici.kt`, `exported`; her çağrıda paket `com.erkan.hat.telefon` ve imza SHA-256 denetlenir.
- **Folio yayın imzası SHA-256:** `E02B921B90661D84BBE3D95B1389371A20828E5CACBD2A76F3AA8644739B4917` (CI `release.yml` kaydı; Hat `hasSigningCertificate` ile doğrular).
- **Veri yolu:** Folio Hat'ın görebileceğini `files/hat/ozet.json`'a yazar (`lib/services/hat/hat_bridge.dart`: açılışta, veritabanı değişince, 30 sn'de bir, uygulamaya dönünce ve arka plan görevinde). Sağlayıcı yalnız bu dosyayı okur; Folio kapalıyken de cevap verir. Dosya yazılırken yarım okunmaz (geçici dosya + rename).
- **Tarihler** epoch ms (`*_MS`, yoksa 0); **tutarlar** biçimli metin + `*_KURUS` (Long). Numara eşleşmesi son 10 hane. Dosya numarası UYAP'taki gibi ("2025/412"), "E." eklenmez.

| URI | Sütunlar (tür) |
|---|---|
| `muvekkil?numara=a,b,…` (en çok 200) | `NUMARA` (sorulan, String), `MID` (String), `AD`, `KURUM` (0/1), `DOSYA`, `ACIK`, `ISTINAF`, `DURDURULMUS` (Int), `GUNCELLEME_MS` (Long) |
| `muvekkil/<MID>/dosyalar` | `DOSYA_KEY`, `NO`, `BIRIM`, `TUR`, `KARSI`, `DURUM` (open/stopped/appeal/closed), `DURUM_YAZI`, `DURUSMA_MS`, `DURUSMA_ISLEM`, `SURE_MS`, `SURE_TUR`, `SON_EVRAK`, `SON_EVRAK_MS`, `SON_NOT` (gizli değilse), `SON_NOT_MS` |
| `muvekkil/<MID>/takvim?gun=60` (1–400) | `TUR` (durusma/sure/is/taksit), `ZAMAN_MS`, `DOSYA_KEY`, `NO`, `BIRIM`, `ISLEM`, `KARSI`, `TUTAR` (taksitte); bugünden itibaren, zamana göre |
| `muvekkil/<MID>/isler` | `IS_ID`, `METIN`, `DOSYA_KEY`, `NO`, `BIRIM`, `ASAMA` (given/running/review), `ASAMA_YAZI`, `ONCELIK` (urgent/high/normal), `SON_MS`; ajandadaki dosyaya bağlı görevler (gizli ve bitmiş yok) + büro görevleri (Tamamlandı/İptal yok); önce Acil, sonra son gün |
| `muvekkil/<MID>/hesap` | Para izni açıksa: özet satırı (`DOSYA_KEY` boş, yalnız TL) + dosya başına `UCRET`, `ODENEN`, `KALAN`, `GECIKEN`, `MASRAF_AVANS` (+ `*_KURUS`), `GECIKEN_ADET`, `SIRADAKI_MS` |
| `muvekkil/<MID>/notlar` | `DOSYA_KEY` (boş = genel), `NO`, `METIN`, `ZAMAN_MS`, `TELEFON` (0/1); gizli olmayan müvekkil notu, dosya notları ve görüşme tutanakları, yeniden eskiye, en çok 50 |
| `muvekkil/eslesmemis` | Numarası olmayan müvekkiller (UYAP telefon vermez; Hat rehberle eşleştirir): `MID`, `AD`, `KURUM` (0/1), `DOSYA`, `ACIK` (Int), `DURUSMA_MS` (Long, en yakın duruşma; yoksa 0). Kartı olmayan müvekkilin `MID`'i `ad:` + katlanmış adı; ona gelen numara ya da not kartını oluşturur. |
| `numara` (insert) | Rehberle eşleştirilen numara: `MID`, `NUMARA`. Hemen o müvekkilin numarası sayılır (`muvekkil?numara=`); Folio açılınca ya da arka plan görevinde (`files/hat/numara/`) kartın telefonuna, doluysa ikinci telefonuna yazılır; ikisi de doluysa yazılmaz. "Bilgi ver" kapalıysa ya da `MID` yoksa null. |
| `durum` | Teşhis: `BILGI`, `PARA`, `NOT` (0/1), `OZET_ADET` (özet yoksa −1), `OZET_MS`, `YAZILDI_MS`, `ESLESMIS_ADET`, `ESLESMEMIS_ADET` |
| `gorusme` (insert) / `gorusme/<id>` (update, delete) | Alanlar: `MID`, `DOSYA_KEYLER`, `NOT`, `BASLANGIC_MS`, `SURE_SN`, `YON` (gelen/giden), `CEVAPLANDI`, `HAT_ID` (zorunlu, ≤64), `HATIRLAT` (yok/durusma_once/tarih), `HATIRLAT_MS`, `BITTI` (1 = kesin). "Hat'tan görüşme notu al" kapalıysa insert null döner. |

- **Yalnız Hat yüklüyse:** Folio Android'de Hat'ın paketini ve imzasını denetler (`hatKurulu`). Hat yoksa Ayarlar'daki Hat bölümü ve müvekkil kartındaki anahtar görünmez, özet dosyası yazılmaz (varsa silinir).
- **Ayarlar** (bu cihazda): "Hat'a müvekkil bilgisi ver" (kapalı), "Para bilgisini de ver" (kapalı; büroda parayı görmeyen cihazda hiç gelmez), "Hat'tan görüşme notu al" (açık). Bilgi kapalıyken her `muvekkil…` sorgusu boş döner.
- **Müvekkil başına:** kartta "Arayınca Hat'ta göster" (alan `hatKapali`, yalnız kapalıyken yazılır, alan alan eşitlenir). Kapalı müvekkil özete hiç girmez.
- **Not kesinleşince** (`BITTI=1`, Folio açılınca ya da arka plan görevinde): seçilen her dosyaya bir **görüşme tutanağı** (`ClientRecordKind.meeting`, `kanal: Telefon`, `konusulanlar` = not, `hat` = "Telefon görüşmesi · 04.12 10:42 · 6 dk"); dosya seçilmediyse müvekkilin genel kaydı. Dosya notunun (`CaseNote`) üstüne yazılmaz: o tek nottur ve eşitlemede çakışırdı. Hatırlatma ajandada görev olur ("duruşmadan önce": duruşmadan bir gün önce 09:00). `HAT_ID` ile çift kayıt olmaz; BITTI'siz taslak 7 gün sonra silinir.

---

## B. Hat tarafı (Kotlin/Compose, `:telefon`)

Kira için yazılmış yapı genelleştirilir; Kira davranışı **değişmez** (mevcut akışı bozma).

### B1. Yapı
- `KiraTakip.kt` örnek alınarak `FolioBaglantisi.kt`: imza doğrulama (`hasSigningCertificate`, Folio SHA-256 Folio oturumunun raporundan), `<queries>` (`com.erkanoz.evrak_convert`, `com.erkanoz.lifeos_ofis`), toplu `muvekkil?numara=` (Aramalar listesi adları için, `KiraTakip.adlariSor` gibi), arama eklenince/bitince akış, taslak/BITTI/sil, `HataKaydi.olay` ile kişisel veri içermeyen teşhis.
- Ortak "bağlı uygulama kartı" katmanı: bir numara hem kiracı hem müvekkilse iki kart kısaltılmış haliyle alt alta (52, sağ telefon).
- Hat'tan aranınca da kart gelmeli (Kira'daki `aramaEkstrasi` / gelen aramada numara sorgusu gibi).

### B2. Arayüz (mockuplara birebir)
- Gelen arama kartı (52c sol, 52d sol): dosya sayıları, **yaklaşan duruşmalar** ayrı bölüm (tarih, gün, saat, dosya no, mahkeme, işlem; adet ayardan, fazlası "+N duruşma daha"), **yapılacak işler** ayrı bölüm (öncelik etiketi Acil/Yüksek/Normal, iş, dosya no, aşama, son gün; adet ayardan, fazlası "+N iş daha"; işe dokununca görüşmede dosyası açılır), **süreler** ayrı bölüm (3 günden az sarı), ücret/masraf (izin varsa), son not. Kilitliyken işler de görünmez.
- Kilitli: yalnız "Folio · müvekkil" (ayara göre).
- Görüşmede müvekkil sayfası, sekmeler **Dosyalar · Takvim · Hesap · Notlar** (52b):
  - Dosyalar: aranır (no, mahkeme, karşı taraf), süzülür (Açık / Tümü / İstinaf / Kapanan), dosyaya dokununca açılır (sıradaki duruşma, süre, son evrak, son not, "Bu dosyaya not", "Folio'da aç").
  - Takvim: Duruşmalar / Süreler / Taksitler / İşler süzgeci, aylara bölünmüş, karşı taraf yazılı (52c sağ).
  - Hesap: ücret, ödenen, kalan, masraf avansı; dosya başına.
  - Notlar: gizli olmayanlar, telefon notları ☎.
- Telefon/kapak: sayfa alttan açılır, görüşme sürer. Fold iç ekran: sol yarı kişi + özet, sağ yarı müvekkil sayfası (Kira'daki 51b/51g yerleşimi).
- Görüşme notu: 12+ dosya arasında yazarak aranan dosya seçimi, birden çok dosya ya da genel, not, hatırlatma (yok / duruşmadan önce / tarih). Dosyadan açıldıysa o dosya seçili.
- Özet: "Folio'ya kaydet" satırı; not yazıldıysa özet kapanınca kesinleşir (BITTI=1), "Atla" taslağı siler (Kira'daki #63 davranışı).
- Tema: kartlar ve sayfa tema rengi + Mica/saydamlık taşır (`Renk.Kart`, `Renk.Sayfa`, `Renk.YuzeyCam`); normal arama/görüşme ekranı bozulmaz; alttan açılan paneller opak (`Renk.KartOpak`).
- Klavye açılınca not alanı görünür kalmalı (`imePadding` + kaydırma, #63'teki gibi).

### B3. Ayarlar
- **Genel** — Ayarlar › Bağlı uygulamalar › Folio (52c):
  - Gelen aramada: Folio kartını göster; dosya sayıları; yaklaşan duruşmalar adedi (Yok/1/3/5/Hepsi); yapılacak işler adedi (Yok/1/3/5/Hepsi, varsayılan 3); süreler (Yok/7/15/30 gün); ücret ve masraf; son not.
  - Görüşmede: açılınca gelen sekme; dosya listesi sırası (Açık / Tümü / Duruşması yakın); sekmelerin sırası (sürükle) ve gizleme.
  - Kilit ekranı: Hiçbir şey / Müvekkil yazısı / Duruşma tarihi.
- **Kişiye özel** — kişi sayfası › Folio görünümü (52c):
  - Bu kişide: Genel ayar / Özel / Gösterme ("Gösterme": aradığında kart çıkmaz).
  - Özel'de genel ayarların hepsi ayrıca; her satırda "Genel: …" yazar.
  - Gösterilecek dosyalar: Hepsi / Seçilenler.
  - Folio'da kapalı bir bilgi (ör. para) burada açılsa da gelmez; satır bunu söyler.
- Ayarlar yedeğe (`Yedek.kt`, `.hat` dosyası) dahil edilir.

### B4. Testler
Birim: numara eşleşmesi, işlerin sıralanması ve adedi, ayar birleşimi (genel + kişiye özel + Folio izni), kilitliyken gizleme, kart seçimi (kiracı + müvekkil). Roborazzi ekran görüntüleri: gelen kart, müvekkil sayfası sekmeleri, Fold yerleşimi, ayar sayfaları — mockuplarla karşılaştırılır.

### B5. Bitince
Ayrı dal + PR (`07erkanoz/hatki-iler`). Telefonda deneme: arama sürmüyorken kurulum (`mCallState=0`), Hat varsayılan telefon uygulaması kalmalı. Birleştirme, sürüm ve kurulum kullanıcı onayıyla.

---

## Sıra

1. Folio oturumu A'yı yapar, kesin sözleşmeyi ve imza SHA-256'sını raporlar.
2. Hat oturumu B'ye başlar; Folio raporu gelene kadar sözleşmeyi bu belgedeki öneriye göre yazar, rapor gelince uydurur.
3. İki PR birlikte telefonda denenir, sonra kullanıcı onayıyla birleştirilir.

## Oturum açarken verilecek kısa istem

- **Folio oturumu** (`~/Projeler/Folio`): "`docs/HAT-ENTEGRASYONU.md`'deki A bölümünü yap. Mockuplar `docs/hat-mockup/`. Bitince sözleşme, imza SHA-256 ve PR'ı raporla; birleştirme."
- **Hat oturumu** (`~/Projeler/Hat/hatki-iler`): "`docs/FOLIO-ENTEGRASYONU.md`'deki B bölümünü yap. Mockuplar `docs/folio-mockup/`. Folio sözleşmesi kesinleşene kadar belgedeki öneriyi kullan; birleştirme."
